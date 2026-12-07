`default_nettype none

module rv32e_fpga_soc #(
    parameter integer CLK_HZ = 50_000_000,
    parameter integer BAUD = 115_200
) (
    input wire clk,
    input wire rst_n,
    input wire uart_in,
    input wire [7:0] gpio_in,
    output reg [7:0] gpio_out,
    output wire uart_out,
    output wire halted,
    output wire [2:0] fault,
    output wire memory_initialized
);
    wire valid, ready, error, instruction_fetch;
    wire [31:0] addr, write_data, read_data;
    wire [3:0] write_mask;

    wire flash_selected = addr[31:24] == 8'h00;
    wire ram_selected = addr[31:23] == 9'h002;
    wire memory_selected = ram_selected || (flash_selected && write_mask == 0);
    wire memory_ready;
    wire [31:0] memory_read_data;

    wire uart_data_selected = addr == 32'h10000000;
    wire uart_status_selected = addr == 32'h10000004;
    wire rx_data_selected = addr == 32'h10000008;
    wire rx_status_selected = addr == 32'h1000000c;
    wire gpio_out_selected = addr == 32'h10000010;
    wire gpio_in_selected = addr == 32'h10000014;
    wire counter_selected = addr == 32'h10000020;
    wire tick_ack_selected = addr == 32'h10000028;
    wire reading = write_mask == 0;
    wire word_write = write_mask == 4'b1111;
    wire uart_write = uart_data_selected && write_mask[0];

    wire uart_busy, rx_available, rx_overrun;
    wire [7:0] rx_data;
    reg timer_pending;
    reg [31:0] counter;
    reg power_ready;
    wire core_rst_n = rst_n && memory_initialized;

    wire flash_cs_n;
    wire ram_cs_n;
    wire mem_sck;
    wire [3:0] dq_out;
    wire [3:0] dq_in;
    wire [3:0] dq_oe;
    wire psram_ready;
    wire qspi_protocol_error_bit;
    wire [2:0] qspi_fault_mode = 3'b000;

    assign ready = valid &&
                   (memory_selected ? memory_ready : !(uart_write && uart_busy));
    assign error = valid &&
                   ((memory_selected && qspi_protocol_error_bit) ||
                    !(memory_selected || gpio_out_selected ||
                      (uart_data_selected && write_mask == 4'b0001) ||
                      (tick_ack_selected && word_write) ||
                      (reading && (uart_status_selected || gpio_in_selected ||
                                   counter_selected || rx_data_selected)) ||
                      ((reading || word_write) && rx_status_selected)));
    assign read_data = memory_selected ? memory_read_data :
                       rx_data_selected ? {24'b0, rx_data} :
                       rx_status_selected ? {30'b0, rx_overrun, rx_available} :
                       uart_status_selected ? {31'b0, !uart_busy} :
                       gpio_in_selected ? {24'b0, gpio_in} :
                       gpio_out_selected ? {24'b0, gpio_out} :
                       counter;

    rv32e_core core (
        .clk(clk),
        .rst_n(core_rst_n),
        .timer_irq(timer_pending),
        .uart_irq(rx_available),
        .debug_halt_request(1'b0),
        .valid(valid),
        .instruction_fetch(instruction_fetch),
        .addr(addr),
        .write_data(write_data),
        .write_mask(write_mask),
        .ready(ready),
        .error(error),
        .read_data(read_data),
        .halted(halted),
        .fault(fault)
    );

    qspi_memory memory (
        .clk(clk),
        .rst_n(rst_n),
        .valid(valid && memory_selected),
        .power_ready(power_ready),
        .initialized(memory_initialized),
        .flash(flash_selected),
        .instruction_fetch(instruction_fetch),
        .addr(flash_selected ? addr[23:0] : {1'b0, addr[22:0]}),
        .write_data(write_data),
        .write_mask(write_mask),
        .ready(memory_ready),
        .read_data(memory_read_data),
        .flash_cs_n(flash_cs_n),
        .ram_cs_n(ram_cs_n),
        .sck(mem_sck),
        .dq_in(dq_in),
        .dq_out(dq_out),
        .dq_oe(dq_oe)
    );

    qspi_slave_model qspi_model (
        .clk(clk),
        .rst_n(rst_n),
        .flash_cs_n(flash_cs_n),
        .ram_cs_n(ram_cs_n),
        .sck(mem_sck),
        .fault_mode(qspi_fault_mode),
        .dq_from_master(dq_out),
        .dq_to_master(dq_in),
        .psram_ready(psram_ready),
        .protocol_error(qspi_protocol_error_bit)
    );

    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) transmitter (
        .clk(clk),
        .rst(!rst_n),
        .start(ready && !error && uart_write),
        .data(write_data[7:0]),
        .tx(uart_out),
        .busy(uart_busy),
        .done()
    );

    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) receiver (
        .clk(clk),
        .rst_n(core_rst_n),
        .serial_in(uart_in),
        .pop(ready && reading && rx_data_selected),
        .clear_overrun(ready && word_write && rx_status_selected && write_data[1]),
        .data(rx_data),
        .available(rx_available),
        .overrun(rx_overrun)
    );

    wire [31:0] next_counter = counter + 1'b1;
    always @(posedge clk) begin
        if (!rst_n) begin
            power_ready <= 1'b0;
            counter <= 32'b0;
            timer_pending <= 1'b0;
            gpio_out <= 8'b0;
        end else begin
            power_ready <= power_ready || next_counter[11];
            counter <= next_counter;
            if (&counter[15:0])
                timer_pending <= 1'b1;
            else if (ready && tick_ack_selected && word_write)
                timer_pending <= 1'b0;
            if (ready && gpio_out_selected && write_mask[0])
                gpio_out <= write_data[7:0];
        end
    end

    wire unused = &{1'b0, psram_ready, dq_oe};
endmodule
