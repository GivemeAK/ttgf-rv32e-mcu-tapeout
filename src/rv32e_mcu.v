`default_nettype none

module rv32e_mcu #(
    parameter integer CLK_HZ = 8_000_000,
    parameter integer BAUD = 115_200
) (
    input wire clk, rst_n, uart_in,
    input wire [7:0] gpio_in,
    output reg [7:0] gpio_out,
    output wire uart_out,
    output wire flash_cs_n, ram_cs_n, mem_sck,
    input wire [3:0] dq_in,
    output wire [3:0] dq_out, dq_oe,
    output wire halted,
    output wire [2:0] fault
);
    wire valid, ready, error, instruction_fetch;
    wire [31:0] addr, write_data, read_data;
    wire [3:0] write_mask;
    // Give both memories time to power up before the first fetch.
    reg power_ready;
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
    wire timer_compare_selected = addr == 32'h1000002c;
    wire timer_status_selected = addr == 32'h10000030;
    wire mcu_status_selected = addr == 32'h10000040;
    wire fault_pc_selected = addr == 32'h10000044;
    wire rx_data_selected = addr == 32'h10000008;
    wire rx_status_selected = addr == 32'h1000000c;
    wire reading = write_mask == 0;
    wire word_write = write_mask == 4'b1111;
    wire uart_busy, rx_available, rx_overrun;
    wire [7:0] rx_data;
    wire tick_ack_selected = addr == 32'h10000028;
    reg timer_pending;
    reg [15:0] timer_compare;
    reg timer_armed;
    wire [23:0] core_fault_pc;
    wire uart_write = uart_data_selected && write_mask[0];
    reg [31:0] counter;

    assign ready = valid && (memory_selected ? ram_ready : !(uart_write && uart_busy));
    assign error = valid && !(memory_selected || gpio_out_selected ||
                             (uart_data_selected && write_mask == 4'b0001) ||
                             (tick_ack_selected && word_write) ||
                             (reading && (uart_status_selected || gpio_in_selected ||
                                          counter_selected || rx_data_selected)) ||
                             ((reading || word_write) &&
                              (timer_compare_selected || timer_status_selected)) ||
                             (reading && (mcu_status_selected || fault_pc_selected)) ||
                             ((reading || word_write) && rx_status_selected));
    assign read_data = memory_selected ? ram_data :
                       rx_data_selected ? {24'b0, rx_data} :
                       rx_status_selected ? {30'b0, rx_overrun, rx_available} :
                       uart_status_selected ? {31'b0, !uart_busy} :
                       gpio_in_selected ? {24'b0, gpio_in} :
                       gpio_out_selected ? {24'b0, gpio_out} :
                       timer_compare_selected ? {16'b0, timer_compare} :
                       timer_status_selected ? {30'b0, timer_pending, timer_armed} :
                       mcu_status_selected ? {28'b0, fault, halted} :
                       fault_pc_selected ? {8'b0, core_fault_pc} :
                       counter;

    rv32e_core core (
        .clk(clk),
        .rst_n(core_reset_n),
        .timer_irq(timer_pending),
        .uart_irq(rx_available),
        .valid(valid),
        .instruction_fetch(instruction_fetch),
        .addr(addr),
        .write_data(write_data),
        .write_mask(write_mask),
        .ready(ready),
        .error(error),
        .read_data(read_data),
        .halted(halted),
        .fault(fault),
        .fault_pc(core_fault_pc)
    );
    qspi_memory memory (
        .clk(clk), .rst_n(rst_n), .valid(valid && memory_selected),
        .power_ready(power_ready), .initialized(memory_initialized),
        .flash(flash_selected), .instruction_fetch(instruction_fetch), .addr(flash_selected ? addr[23:0] : {1'b0, addr[22:0]}),
        .write_data(write_data), .write_mask(write_mask),
        .ready(ram_ready), .read_data(ram_data), .flash_cs_n(flash_cs_n),
        .ram_cs_n(ram_cs_n), .sck(mem_sck), .dq_in(dq_in), .dq_out(dq_out), .dq_oe(dq_oe)
    );
    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) uart (
        .clk(clk), .rst(!rst_n), .start(ready && !error && uart_write),
        .data(write_data[7:0]), .tx(uart_out), .busy(uart_busy), .done()
    );
    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) receiver (
        .clk(clk), .rst_n(rst_n), .serial_in(uart_in),
        .pop(ready && reading && rx_data_selected),
        .clear_overrun(ready && word_write && rx_status_selected && write_data[1]),
        .data(rx_data), .available(rx_available), .overrun(rx_overrun)
    );
    wire [31:0] next_counter = counter + 1'b1;
    wire timer_match = timer_armed && counter[15:0] == timer_compare;
    wire timer_disarm_write =
        ready && word_write && timer_status_selected && !write_data[0];
    always @(posedge clk) begin
        if (!rst_n) begin
            power_ready <= 0;
            timer_pending <= 0;
            timer_compare <= 16'hffff;
            timer_armed <= 0;
            counter <= 0;
            gpio_out <= 0;
        end else begin
            power_ready <= power_ready || next_counter[11];
            counter <= next_counter;
            if (ready && word_write && timer_compare_selected)
                timer_compare <= write_data[15:0];
            if (ready && word_write && timer_status_selected)
                timer_armed <= write_data[0];
            if (timer_match && !timer_disarm_write) begin
                timer_pending <= 1;
                timer_armed <= 0;
            end else if (!timer_armed && &counter[15:0]) timer_pending <= 1;
            else if (ready && tick_ack_selected && word_write) timer_pending <= 0;
            if (ready && gpio_out_selected && write_mask[0])
                gpio_out <= write_data[7:0];
        end
    end
endmodule
