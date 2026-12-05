`default_nettype none

module rv32e_mcu #(
    parameter integer CLK_HZ = 4_000_000,
    parameter integer BAUD = 115_200
) (
    input wire clk, rst_n,
    input wire [7:0] gpio_in,
    output reg [7:0] gpio_out,
    output wire uart_out,
    output wire ram_cs_n, ram_sck, ram_mosi, ram_drive,
    input wire ram_miso,
    output wire halted,
    output wire [2:0] fault
);
    wire valid, ready, error, instruction_fetch;
    wire [31:0] addr, write_data, read_data;
    wire [3:0] write_mask;
    wire ram_selected = addr[31:16] == 0;
    wire ram_ready;
    wire [31:0] ram_data;
    wire uart_data_selected = addr == 32'h10000000;
    wire uart_status_selected = addr == 32'h10000004;
    wire gpio_out_selected = addr == 32'h10000010;
    wire gpio_in_selected = addr == 32'h10000014;
    wire counter_selected = addr == 32'h10000020;
    wire spi_counter_selected = addr == 32'h10000024;
    wire uart_busy;
    wire uart_write = uart_data_selected && write_mask[0];
    reg [31:0] counter;
    reg [31:0] spi_counter;
    reg previous_cs_n;

    assign ram_drive = rst_n;
    assign ready = valid && (ram_selected ? ram_ready : !(uart_write && uart_busy));
    assign error = valid && !(ram_selected || gpio_out_selected ||
                             (uart_data_selected && write_mask == 4'b0001) ||
                             (write_mask == 0 &&
                              (uart_status_selected || gpio_in_selected || counter_selected || spi_counter_selected)));
    assign read_data = ram_selected ? ram_data :
                       uart_status_selected ? {31'b0, !uart_busy} :
                       gpio_in_selected ? {24'b0, gpio_in} :
                       gpio_out_selected ? {24'b0, gpio_out} :
                       spi_counter_selected ? spi_counter : counter;

    rv32e_core core (.*);
    spi_ram memory (
        .clk(clk), .rst_n(rst_n), .valid(valid && ram_selected), .addr(addr[15:0]),
        .instruction_fetch(instruction_fetch), .write_data(write_data), .write_mask(write_mask),
        .ready(ram_ready), .read_data(ram_data),
        .cs_n(ram_cs_n), .sck(ram_sck), .mosi(ram_mosi), .miso(ram_miso)
    );
    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) uart (
        .clk(clk), .rst(!rst_n), .start(ready && !error && uart_write),
        .data(write_data[7:0]), .tx(uart_out), .busy(uart_busy), .done()
    );
    always @(posedge clk) begin
        if (!rst_n) begin
            counter <= 0;
            spi_counter <= 0;
            previous_cs_n <= 1'b1;
            gpio_out <= 0;
        end else begin
            counter <= counter + 1'b1;
            previous_cs_n <= ram_cs_n;
            if (previous_cs_n && !ram_cs_n)
                spi_counter <= spi_counter + 1'b1;
            if (ready && gpio_out_selected && write_mask[0])
                gpio_out <= write_data[7:0];
        end
    end
endmodule
