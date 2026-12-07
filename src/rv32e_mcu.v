`default_nettype none

module rv32e_mcu #(
    parameter integer CLK_HZ = 8_000_000,
    parameter integer BAUD = 115_200
) (
    input wire clk, rst_n, uart_in,
    input wire debug_halt_request,
    input wire [7:0] gpio_in,
    output reg [7:0] gpio_out,
    output wire uart_out,
    output wire flash_cs_n, ram_cs_n, mem_sck,
    input wire [3:0] dq_in,
    output wire [3:0] dq_out, dq_oe,
    output wire halted,
    output wire [2:0] fault,
    output wire [31:0] debug_pc,
    output wire [31:0] debug_instruction,
    output wire [31:0] debug_memory_address,
    output wire [2:0] debug_state,
    output wire memory_initialized
);
    wire valid, ready, error, instruction_fetch;
    wire [31:0] addr, write_data, read_data;
    wire [3:0] write_mask;
    // Give both memories time to power up before the first fetch.
    reg power_ready;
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
    wire rx_data_selected = addr == 32'h10000008;
    wire rx_status_selected = addr == 32'h1000000c;
    wire reading = write_mask == 0;
    wire word_write = write_mask == 4'b1111;
    wire uart_busy, rx_available, rx_overrun;
    wire [7:0] rx_data;
    wire tick_ack_selected = addr == 32'h10000028;
    reg timer_pending;
    wire uart_write = uart_data_selected && write_mask[0];
    reg [31:0] counter;
    reg [1:0] debug_halt_sync;

    assign ready = valid && (memory_selected ? ram_ready : !(uart_write && uart_busy));
    assign error = valid && !(memory_selected || gpio_out_selected ||
                             (uart_data_selected && write_mask == 4'b0001) ||
                             (tick_ack_selected && word_write) ||
                             (reading && (uart_status_selected || gpio_in_selected ||
                                          counter_selected || rx_data_selected)) ||
                             ((reading || word_write) && rx_status_selected));
    assign read_data = memory_selected ? ram_data :
                       rx_data_selected ? {24'b0, rx_data} :
                       rx_status_selected ? {30'b0, rx_overrun, rx_available} :
                       uart_status_selected ? {31'b0, !uart_busy} :
                       gpio_in_selected ? {24'b0, gpio_in} :
                       gpio_out_selected ? {24'b0, gpio_out} :
                       counter;

    rv32e_core core (
        .clk(clk),
        .rst_n(core_reset_n),
        .timer_irq(timer_pending),
        .uart_irq(rx_available),
        .debug_halt_request(debug_halt_sync[1]),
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
        .debug_pc(debug_pc),
        .debug_instruction(debug_instruction),
        .debug_memory_address(debug_memory_address),
        .debug_state(debug_state)
    );
    qspi_memory memory (
        .clk(clk), .rst_n(rst_n), .valid(valid && memory_selected),
        .power_ready(power_ready), .initialized(memory_initialized),
        .flash(flash_selected), .instruction_fetch(instruction_fetch), .addr(flash_selected ? addr[23:0] : {1'b0, addr[22:0]}),
        .write_data(write_data), .write_mask(write_mask),
        .ready(ram_ready), .read_data(ram_data), .flash_cs_n(flash_cs_n),
        .ram_cs_n(ram_cs_n), .sck(mem_sck), .dq_in(dq_in), .dq_out(dq_out), .dq_oe(dq_oe)
    );
    wire cpu_uart_start = ready && !error && uart_write;
    wire packet_uart_start;
    wire [7:0] packet_uart_data;
    wire uart_done;
    wire fault_halt =
        debug_state == 3'd4 && fault != 0 && fault != 3'd5;

    debug_uart_packet debug_packet (
        .clk(clk),
        .rst(!rst_n),
        .trigger(fault_halt),
        .fault(fault),
        .pc(debug_pc),
        .instruction(debug_instruction),
        .memory_address(debug_memory_address),
        .core_state(debug_state),
        .tx_busy(uart_busy),
        .tx_done(uart_done),
        .start(packet_uart_start),
        .data(packet_uart_data)
    );

    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) uart (
        .clk(clk),
        .rst(!rst_n),
        .start(cpu_uart_start || packet_uart_start),
        .data(cpu_uart_start ? write_data[7:0] : packet_uart_data),
        .tx(uart_out),
        .busy(uart_busy),
        .done(uart_done)
    );
    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) receiver (
        .clk(clk), .rst_n(rst_n), .serial_in(uart_in),
        .pop(ready && reading && rx_data_selected),
        .clear_overrun(ready && word_write && rx_status_selected && write_data[1]),
        .data(rx_data), .available(rx_available), .overrun(rx_overrun)
    );
    wire [31:0] next_counter = counter + 1'b1;
    always @(posedge clk) begin
        if (!rst_n) begin
            power_ready <= 0;
            timer_pending <= 0;
            counter <= 0;
            gpio_out <= 0;
            debug_halt_sync <= 0;
        end else begin
            power_ready <= power_ready || next_counter[11];
            counter <= next_counter;
            debug_halt_sync <= {debug_halt_sync[0], debug_halt_request};
            if (&counter[15:0]) timer_pending <= 1;
            else if (ready && tick_ack_selected && word_write) timer_pending <= 0;
            if (ready && gpio_out_selected && write_mask[0])
                gpio_out <= write_data[7:0];
        end
    end
endmodule
