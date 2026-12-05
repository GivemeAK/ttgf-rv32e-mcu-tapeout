`default_nettype none

module rv32e_core (
    input wire clk,
    input wire rst_n,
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
    output reg [2:0] fault
);
    localparam FETCH = 3'd0, EXECUTE = 3'd1, MEMORY = 3'd2,
               WRITEBACK = 3'd3, HALT = 3'd4, DECODE = 3'd5;
    localparam ILLEGAL = 3'd1, MISALIGNED = 3'd2, BUS_ERROR = 3'd3,
               ECALL = 3'd4, BREAKPOINT = 3'd5;
    reg [2:0] state;
    reg [31:0] pc, instruction;
    wire [31:0] registers [0:15];
    assign registers[0] = 32'b0;
    reg [31:0] writeback_data;
    reg [15:0] writeback_enable;

    // Separate result selection and destination decode from the register-file write.
    genvar register_index;
    generate
        for (register_index = 1; register_index < 16; register_index = register_index + 1) begin : write_register
            reg [31:0] value;
            always @(posedge clk)
                if (rst_n && writeback_enable[register_index])
                    value <= writeback_data;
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

    assign instruction_fetch = state == FETCH;
    assign valid = rst_n && (state == FETCH || state == MEMORY);
    assign halted = state == HALT;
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
                case (instruction)
                    32'h00000073: exception = ECALL;
                    32'h00100073: exception = BREAKPOINT;
                    default: exception = ILLEGAL;
                endcase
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

    always @(posedge clk) begin
        writeback_enable <= 0;
        if (!rst_n) begin
            state <= FETCH;
            pc <= 0;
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
            DECODE: begin
                a <= rs1_value;
                b <= rs2_value;
                operand <= decoded_operand;
                // The carry crosses the cycle boundary instead of a 32-bit adder.
                add_low <= {1'b0, rs1_value[15:0]} + {1'b0, add_rhs[15:0]} +
                           {16'b0, subtract};
                add_rhs_high <= add_rhs[31:16];
                state <= EXECUTE;
            end
            EXECUTE: begin
                if (exception != 0) begin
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
                    if (uses_rd && rd != 0) begin
                        writeback_enable <= 16'b1 << rd[3:0];
                        writeback_data <= result;
                        state <= WRITEBACK;
                    end else state <= FETCH;
                end
            end
            MEMORY: if (ready) begin
                if (error) begin
                    fault <= BUS_ERROR;
                    state <= HALT;
                end else begin
                    pc <= pc + 4;
                    if (memory_destination != 0) begin
                        writeback_enable <= 16'b1 << memory_destination;
                        writeback_data <= load_result;
                        state <= WRITEBACK;
                    end else state <= FETCH;
                end
            end
            WRITEBACK: state <= FETCH;
            default: state <= HALT;
        endcase
    end
endmodule
