`default_nettype none

module rv32e_mcu #(
    parameter integer CLK_HZ = 8_000_000,
    parameter integer BAUD = 115_200
) (
    input wire clk, rst_n,
    input wire [7:0] gpio_in,
    output reg [7:0] gpio_out,
    output wire uart_out,
    output wire flash_cs_n, ram_cs_n, mem_sck,
    input wire [3:0] dq_in,
    output wire [3:0] dq_out, dq_oe,
    output wire halted,
    output wire [2:0] fault
);
    wire valid, ready, error;
    wire [31:0] addr, write_data, read_data;
    wire [3:0] write_mask;
    // Give both memories time to power up before the first fetch.
    reg [11:0] powerup;
    wire memory_initialized;
    wire core_reset_n = rst_n && memory_initialized;
    wire flash_selected = addr[31:24] == 8'h00;
    wire ram_selected = addr[31:23] == 9'h002;
    wire memory_selected = ram_selected || (flash_selected && write_mask == 0);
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

    assign ready = valid && (memory_selected ? ram_ready : !(uart_write && uart_busy));
    assign error = valid && !(memory_selected || gpio_out_selected ||
                             (uart_data_selected && write_mask == 4'b0001) ||
                             (write_mask == 0 &&
                              (uart_status_selected || gpio_in_selected || counter_selected || spi_counter_selected)));
    assign read_data = memory_selected ? ram_data :
                       uart_status_selected ? {31'b0, !uart_busy} :
                       gpio_in_selected ? {24'b0, gpio_in} :
                       gpio_out_selected ? {24'b0, gpio_out} :
                       spi_counter_selected ? spi_counter : counter;

    rv32e_core core (.rst_n(core_reset_n), .instruction_fetch(), .*);
    qspi_memory memory (
        .clk(clk), .rst_n(rst_n), .valid(valid && memory_selected),
        .power_ready(powerup[11]), .initialized(memory_initialized),
        .flash(flash_selected), .addr(flash_selected ? addr[23:0] : {1'b0, addr[22:0]}),
        .write_data(write_data), .write_mask(write_mask),
        .ready(ram_ready), .read_data(ram_data), .flash_cs_n(flash_cs_n),
        .ram_cs_n(ram_cs_n), .sck(mem_sck), .dq_in(dq_in), .dq_out(dq_out), .dq_oe(dq_oe)
    );
    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) uart (
        .clk(clk), .rst(!rst_n), .start(ready && !error && uart_write),
        .data(write_data[7:0]), .tx(uart_out), .busy(uart_busy), .done()
    );
    always @(posedge clk) begin
        if (!rst_n) begin
            powerup <= 0;
            counter <= 0;
            spi_counter <= 0;
            previous_cs_n <= 1'b1;
            gpio_out <= 0;
        end else begin
            if (!powerup[11]) powerup <= powerup + 1'b1;
            counter <= counter + 1'b1;
            previous_cs_n <= ram_cs_n && flash_cs_n;
            if (previous_cs_n && !(ram_cs_n && flash_cs_n))
                spi_counter <= spi_counter + 1'b1;
            if (ready && gpio_out_selected && write_mask[0])
                gpio_out <= write_data[7:0];
        end
    end
endmodule
