`default_nettype none

module tt_um_sherlock_rv32e (
    input wire [7:0] ui_in, uio_in,
    output wire [7:0] uo_out, uio_out, uio_oe,
    input wire ena, clk, rst_n
);
    wire uart_out, ram_cs_n, ram_sck, ram_mosi, ram_drive, halted;
    wire [2:0] fault;
    wire running = ena && rst_n;

    assign uio_out = {1'b0, |fault, halted, uart_out, 1'b0, ram_mosi, ram_sck, ram_cs_n};
    assign uio_oe = {1'b0, {3{ena}}, 1'b0, {3{ram_drive}}};

    rv32e_mcu mcu (
        .clk(clk), .rst_n(running), .gpio_in(ui_in), .gpio_out(uo_out),
        .uart_out(uart_out), .ram_cs_n(ram_cs_n), .ram_sck(ram_sck),
        .ram_mosi(ram_mosi), .ram_drive(ram_drive), .ram_miso(uio_in[3]),
        .halted(halted), .fault(fault)
    );
    wire unused = &{uio_in[7:4], uio_in[2:0], 1'b0};
endmodule
