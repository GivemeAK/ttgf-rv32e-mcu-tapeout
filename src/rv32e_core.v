`default_nettype none

module rv32e_core (
    input wire clk,
    input wire rst_n, timer_irq, uart_irq, debug_halt_request,
    // A request stays stable until ready. Reads return an aligned little-endian word.
    output wire valid,
    output wire instruction_fetch,
    output reg [31:0] addr,
    output wire [31:0] write_data,
    output wire [3:0] write_mask,
    input wire ready,
    input wire error,
    input wire [31:0] read_data,
    output wire halted,
    output reg [2:0] fault,
    output wire [31:0] debug_pc,
    output wire [31:0] debug_instruction,
    output wire [31:0] debug_memory_address,
    output wire [2:0] debug_state
);
    localparam FETCH = 3'd0, EXECUTE = 3'd1, MEMORY = 3'd2,
               HALT = 3'd4, DECODE = 3'd5, DEBUG_HALT = 3'd6;
    localparam ILLEGAL = 3'd1, MISALIGNED = 3'd2, BUS_ERROR = 3'd3,
               ECALL = 3'd4, BREAKPOINT = 3'd5;
    reg [2:0] state;
    reg [31:0] pc, instruction;
    wire [31:0] registers [0:15];
    assign registers[0] = 32'b0;
    // Register writes are staged for one cycle. The following fetch lasts at
    // least one cycle, so this removes the state-machine fanout from the
    // register-file write path without adding an architectural stall.
    reg [15:0] write_pending;
    reg [31:0] write_back_data;

    genvar register_index;
    generate
        for (register_index = 1; register_index < 16; register_index = register_index + 1) begin : write_register
            reg [31:0] value;
            always @(posedge clk)
                if (rst_n && write_pending[register_index])
                    value <= write_back_data;
            assign registers[register_index] = value;
        end
    endgenerate
    reg [31:0] memory_address, memory_data;
    reg [3:0] memory_mask;
    reg [2:0] memory_kind;
    reg [3:0] memory_destination;

    wire [4:0] rd = instruction[11:7];
    wire [4:0] rs1 = instruction[19:15];
    wire [4:0] rs2 = instruction[24:20];
    wire [2:0] funct3 = instruction[14:12];
    wire [6:0] funct7 = instruction[31:25];
    wire [31:0] rs1_value = registers[rs1[3:0]];
    wire [31:0] rs2_value = registers[rs2[3:0]];
    reg [31:0] a, b, operand;
    reg [16:0] add_low;
    reg [15:0] add_rhs_high;
    wire [31:0] imm_i = {{20{instruction[31]}}, instruction[31:20]};
    wire [31:0] imm_s = {{20{instruction[31]}}, instruction[31:25], instruction[11:7]};
    wire [31:0] imm_b = {{19{instruction[31]}}, instruction[31], instruction[7],
                         instruction[30:25], instruction[11:8], 1'b0};
    wire [31:0] imm_u = {instruction[31:12], 12'b0};
    wire [31:0] imm_j = {{11{instruction[31]}}, instruction[31], instruction[19:12],
                         instruction[20], instruction[30:21], 1'b0};

    wire [31:0] decoded_operand = instruction[5] ? rs2_value : imm_i;
    wire subtract = instruction[5] && instruction[30];
    wire [31:0] add_rhs = decoded_operand ^ {32{subtract}};
    wire [15:0] add_high = a[31:16] + add_rhs_high + {15'b0, add_low[16]};

    localparam [31:0] TRAP_VECTOR = 32'h10;
    localparam [11:0] MSTATUS = 12'h300, MIE = 12'h304, MTVEC = 12'h305,
                      MEPC = 12'h341, MCAUSE = 12'h342, MIP = 12'h344;
    // Only Flash and PSRAM contain executable addresses; instructions are word aligned.
    reg [24:2] saved_pc;
    reg vector_armed;
    reg global_ie, previous_ie, timer_ie, uart_ie;
    reg cause_async, cause_timer;
    wire take_uart = uart_irq && uart_ie;
    wire take_irq = state == DECODE && vector_armed && global_ie && (take_uart || (timer_irq && timer_ie));
    wire [11:0] csr = instruction[31:20];
    wire csr_instruction = instruction[6:0] == 7'h73 && funct3 != 0;
    wire csr_immediate = funct3[2];
    wire csr_write = funct3 == 1 || funct3 == 5 || rs1 != 0;
    wire is_mret = instruction == 32'h30200073;
    wire [31:0] return_pc = {7'b0, saved_pc, 2'b0};
    reg [31:0] csr_value;
    always @* begin
        csr_value = 0;
        case (csr)
            MSTATUS: begin
                csr_value[12:11] = 2'b11;
                csr_value[7] = previous_ie;
                csr_value[3] = global_ie;
            end
            MIE: begin csr_value[11] = uart_ie; csr_value[7] = timer_ie; end
            MTVEC: csr_value = vector_armed ? TRAP_VECTOR : 0;
            MEPC: csr_value = return_pc;
            MCAUSE: begin
                csr_value[31] = cause_async;
                csr_value[3:0] = cause_timer ? 4'd7 : 4'd11;
            end
            MIP: begin csr_value[11] = uart_irq; csr_value[7] = timer_irq; end
            default: csr_value = 0;
        endcase
    end
    wire [31:0] csr_source = csr_immediate ? {27'b0, instruction[19:15]} : a;
    wire [31:0] csr_new = funct3[1:0] == 1 ? csr_source :
                          funct3[1:0] == 2 ? csr_value | csr_source :
                          csr_value & ~csr_source;

    assign instruction_fetch = state == FETCH;
    assign valid = rst_n && (state == FETCH || state == MEMORY);
    assign halted = state == HALT || state == DEBUG_HALT;
    assign debug_pc = pc;
    assign debug_instruction = instruction;
    assign debug_memory_address = memory_address;
    assign debug_state = state;
    assign write_data = memory_data;
    assign write_mask = state == MEMORY ? memory_mask : 4'b0;
    always @* addr = state == MEMORY ? {memory_address[31:2], 2'b00} : pc;

    reg [31:0] next_pc, result, effective_address;
    reg [3:0] store_mask;
    reg [2:0] exception;
    reg uses_rd, uses_rs1, uses_rs2, access_memory, store, branch_taken;
    reg register_alu;
    always @* begin
        next_pc = pc + 4;
        result = 0;
        effective_address = 0;
        store_mask = 0;
        exception = 0;
        uses_rd = 0;
        uses_rs1 = 0;
        uses_rs2 = 0;
        access_memory = 0;
        store = 0;
        branch_taken = 0;
        register_alu = instruction[5];
        case (instruction[6:0])
            7'h37, 7'h17: begin
                uses_rd = 1;
                result = instruction[5] ? imm_u : pc + imm_u;
            end
            7'h6f, 7'h67: begin
                uses_rd = 1;
                uses_rs1 = !instruction[3];
                result = pc + 4;
                next_pc = uses_rs1 ? ((a + imm_i) & 32'hfffffffe) : pc + imm_j;
                if (uses_rs1 && funct3 != 0) exception = ILLEGAL;
            end
            7'h63: begin
                uses_rs1 = 1;
                uses_rs2 = 1;
                case (funct3)
                    0: branch_taken = a == b;
                    1: branch_taken = a != b;
                    4: branch_taken = $signed(a) < $signed(b);
                    5: branch_taken = $signed(a) >= $signed(b);
                    6: branch_taken = a < b;
                    7: branch_taken = a >= b;
                    default: exception = ILLEGAL;
                endcase
                if (branch_taken) next_pc = pc + imm_b;
            end
            7'h03, 7'h23: begin
                store = instruction[5];
                uses_rd = !store;
                uses_rs1 = 1;
                uses_rs2 = store;
                access_memory = 1;
                effective_address = a + (store ? imm_s : imm_i);
                case (funct3)
                    0, 4: store_mask = 4'b0001 << effective_address[1:0];
                    1, 5: begin
                        store_mask = 4'b0011 << effective_address[1:0];
                        if (effective_address[0]) exception = MISALIGNED;
                    end
                    2: begin
                        store_mask = 4'b1111;
                        if (effective_address[1:0] != 0) exception = MISALIGNED;
                    end
                    default: exception = ILLEGAL;
                endcase
                if (store && funct3 > 2) exception = ILLEGAL;
            end
            7'h13, 7'h33: begin
                uses_rd = 1;
                uses_rs1 = 1;
                uses_rs2 = register_alu;
                if (register_alu && funct7 != 0 &&
                    !(funct7 == 7'h20 && (funct3 == 0 || funct3 == 5)))
                    exception = ILLEGAL;
                case (funct3)
                    0: result = {add_high, add_low[15:0]};
                    1: begin
                        result = a << operand[4:0];
                        if (funct7 != 0) exception = ILLEGAL;
                    end
                    2: result = {31'b0, $signed(a) < $signed(operand)};
                    3: result = {31'b0, a < operand};
                    4: result = a ^ operand;
                    5: begin
                        if (instruction[30]) result = $signed(a) >>> operand[4:0];
                        else result = a >> operand[4:0];
                        if (funct7 != 0 && funct7 != 7'h20) exception = ILLEGAL;
                    end
                    6: result = a | operand;
                    7: result = a & operand;
                endcase
            end
            // The bus completes each transaction before another can begin.
            7'h0f: if (funct3 != 0) exception = ILLEGAL;
            7'h73: begin
                if (csr_instruction) begin
                    uses_rd = 1;
                    uses_rs1 = !csr_immediate;
                    result = csr_value;
                    if (!(funct3 == 1 || funct3 == 2 || funct3 == 3 ||
                          funct3 == 5 || funct3 == 6 || funct3 == 7))
                        exception = ILLEGAL;
                    case (csr)
                        MSTATUS, MIE: ;
                        MEPC, MTVEC:
                            if (csr_write && funct3 != 1 && funct3 != 5)
                                exception = ILLEGAL;
                        MCAUSE, MIP: if (csr_write) exception = ILLEGAL;
                        default: exception = ILLEGAL;
                    endcase
                end else if (is_mret) next_pc = return_pc;
                else if (instruction == 32'h00000073) exception = ECALL;
                else if (instruction == 32'h00100073) exception = BREAKPOINT;
                else exception = ILLEGAL;
            end
            default: exception = ILLEGAL;
        endcase
        if ((uses_rd && rd[4]) || (uses_rs1 && rs1[4]) || (uses_rs2 && rs2[4]))
            exception = ILLEGAL;
        if (exception == 0 && next_pc[1:0] != 0) exception = MISALIGNED;
    end

    wire [31:0] load_value = read_data >> {memory_address[1:0], 3'b0};
    reg [31:0] load_result;
    always @* begin
        case (memory_kind)
            0: load_result = {{24{load_value[7]}}, load_value[7:0]};
            1: load_result = {{16{load_value[15]}}, load_value[15:0]};
            4: load_result = {24'b0, load_value[7:0]};
            5: load_result = {16'b0, load_value[15:0]};
            default: load_result = load_value;
        endcase
    end
    wire write_back_valid =
        (state == EXECUTE && exception == 0 && !access_memory &&
         uses_rd && rd != 0) ||
        (state == MEMORY && ready && !error && memory_destination != 0);
    wire [3:0] write_back_destination =
        state == MEMORY ? memory_destination : rd[3:0];
    wire [31:0] write_back_result =
        state == MEMORY ? load_result : result;

    always @(posedge clk) begin
        if (!rst_n) begin
            write_pending <= 16'b0;
            write_back_data <= 32'b0;
        end else begin
            write_pending <= 16'b0;
            if (write_back_valid) begin
                write_pending[write_back_destination] <= 1'b1;
                write_back_data <= write_back_result;
            end
        end
    end

    wire take_ecall = state == EXECUTE && vector_armed && exception == ECALL;
    always @(posedge clk) begin
        if (!rst_n) begin
            vector_armed <= 0;
            global_ie <= 0;
            previous_ie <= 0;
            timer_ie <= 0;
            uart_ie <= 0;
            saved_pc <= 0;
            cause_async <= 0;
            cause_timer <= 0;
        end else if (take_irq || take_ecall) begin
            saved_pc <= pc[24:2];
            previous_ie <= global_ie;
            global_ie <= 0;
            cause_async <= take_irq;
            cause_timer <= take_irq && !take_uart;
        end else if (state == EXECUTE && exception == 0) begin
            if (is_mret) begin
                global_ie <= previous_ie;
                previous_ie <= 1;
            end else if (csr_instruction && csr_write) begin
                case (csr)
                    MSTATUS: begin global_ie <= csr_new[3]; previous_ie <= csr_new[7]; end
                    MIE: begin uart_ie <= csr_new[11]; timer_ie <= csr_new[7]; end
                    MTVEC: vector_armed <= csr_source[4];
                    MEPC: saved_pc <= csr_source[24:2];
                    default: ;
                endcase
            end
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= FETCH;
            pc <= 0;
            instruction <= 0;
            memory_address <= 0;
            fault <= 0;
        end else case (state)
            FETCH: if (ready) begin
                if (error) begin
                    fault <= BUS_ERROR;
                    state <= HALT;
                end else begin
                    instruction <= read_data;
                    state <= DECODE;
                end
            end
            // At DECODE the fetch has completed and no data request is in flight.
            DECODE: if (debug_halt_request) begin
                state <= DEBUG_HALT;
            end else if (take_irq) begin
                pc <= TRAP_VECTOR;
                state <= FETCH;
            end else begin
                a <= csr_instruction && csr_immediate ?
                     {27'b0, instruction[19:15]} : rs1_value;
                b <= rs2_value;
                operand <= decoded_operand;
                // The carry crosses the cycle boundary instead of a 32-bit adder.
                add_low <= {1'b0, rs1_value[15:0]} + {1'b0, add_rhs[15:0]} +
                           {16'b0, subtract};
                add_rhs_high <= add_rhs[31:16];
                state <= EXECUTE;
            end
            EXECUTE: begin
                if (take_ecall) begin
                    pc <= TRAP_VECTOR;
                    state <= FETCH;
                end else if (exception != 0) begin
                    fault <= exception;
                    state <= HALT;
                end else if (access_memory) begin
                    memory_address <= effective_address;
                    memory_data <= b << {effective_address[1:0], 3'b0};
                    memory_mask <= store ? store_mask : 4'b0;
                    memory_kind <= funct3;
                    memory_destination <= store ? 4'b0 : rd[3:0];
                    state <= MEMORY;
                end else begin
                    pc <= next_pc;
                    state <= FETCH;
                end
            end
            MEMORY: if (ready) begin
                if (error) begin
                    fault <= BUS_ERROR;
                    state <= HALT;
                end else begin
                    pc <= pc + 4;
                    state <= FETCH;
                end
            end
            DEBUG_HALT: if (!debug_halt_request) begin
                state <= FETCH;
            end
            default: state <= HALT;
        endcase
    end

`ifdef FORMAL
    always @(posedge clk) begin
        if (rst_n) begin
            assert (registers[0] == 32'b0);
            assert (state <= DEBUG_HALT);
            assert (state != 3'd3);
            assert (write_pending[0] == 1'b0);
            assert (!cause_timer || cause_async);
        end
    end
`endif
endmodule
