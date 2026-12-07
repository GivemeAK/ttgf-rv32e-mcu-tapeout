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
    wire running = ena && rst_n;

    assign uio_out = {1'b1, ram_cs_n, dq_out[3:2], mem_sck, dq_out[1:0], flash_cs_n};
    assign uio_oe = running ? {2'b11, dq_oe[3:2], 1'b1, dq_oe[1:0], 1'b1} : 8'b0;
    assign uo_out = {gpio_out[7], |fault, halted, uart_out, gpio_out[3:0]};

    rv32e_mcu #(.CLK_HZ(16_000_000), .BAUD(115_200)) mcu (
        .clk(clk), .rst_n(running), .gpio_in(ui_in), .uart_in(ui_in[3]), .gpio_out(gpio_out),
        .uart_out(uart_out), .flash_cs_n(flash_cs_n), .ram_cs_n(ram_cs_n),
        .mem_sck(mem_sck), .dq_in({uio_in[5:4], uio_in[2:1]}),
        .dq_out(dq_out), .dq_oe(dq_oe), .halted(halted), .fault(fault)
    );
    wire unused = &{uio_in[7:6], uio_in[3], uio_in[0], gpio_out[6:4], 1'b0};
endmodule
