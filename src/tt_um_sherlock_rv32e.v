`default_nettype none

module tt_um_sherlock_rv32e (
    input wire [7:0] ui_in, uio_in,
    output wire [7:0] uo_out, uio_out, uio_oe,
    input wire ena, clk, rst_n
);
    wire uart_out, flash_cs_n, ram_cs_n, mem_sck, halted;
    wire [2:0] fault;
    wire [3:0] dq_out, dq_oe;
    wire [7:0] gpio_out;
    wire [31:0] debug_pc, debug_instruction, debug_memory_address;
    wire [2:0] debug_state;
    wire running = ena && rst_n;
    wire debug_view = ui_in[7];
    reg [7:0] debug_byte;

    assign uio_out = {1'b1, ram_cs_n, dq_out[3:2], mem_sck, dq_out[1:0], flash_cs_n};
    assign uio_oe = running ? {2'b11, dq_oe[3:2], 1'b1, dq_oe[1:0], 1'b1} : 8'b0;
    assign uo_out = debug_view ?
                    debug_byte :
                    {gpio_out[7], |fault, halted, uart_out, gpio_out[3:0]};

    always @* begin
        case (ui_in[6:4])
            3'd0: debug_byte = debug_pc[7:0];
            3'd1: debug_byte = debug_pc[15:8];
            3'd2: debug_byte = debug_pc[23:16];
            3'd3: debug_byte = debug_instruction[7:0];
            3'd4: debug_byte = debug_instruction[15:8];
            3'd5: debug_byte = debug_memory_address[7:0];
            3'd6: debug_byte = debug_memory_address[15:8];
            default:
                debug_byte = {
                    halted,
                    |fault,
                    fault,
                    debug_state
                };
        endcase
    end

    rv32e_mcu mcu (
        .clk(clk), .rst_n(running), .debug_halt_request(ui_in[0]),
        .gpio_in(ui_in), .uart_in(ui_in[3]), .gpio_out(gpio_out),
        .uart_out(uart_out), .flash_cs_n(flash_cs_n), .ram_cs_n(ram_cs_n),
        .mem_sck(mem_sck), .dq_in({uio_in[5:4], uio_in[2:1]}),
        .dq_out(dq_out), .dq_oe(dq_oe), .halted(halted), .fault(fault),
        .debug_pc(debug_pc),
        .debug_instruction(debug_instruction),
        .debug_memory_address(debug_memory_address),
        .debug_state(debug_state)
    );
    wire unused = &{uio_in[7:6], uio_in[3], uio_in[0], gpio_out[6:4], 1'b0};
endmodule
