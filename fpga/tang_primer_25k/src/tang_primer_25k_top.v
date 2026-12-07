`default_nettype none

module tang_primer_25k_top (
    input wire clk,
    input wire reset_button,
    input wire uart_rx,
    output wire uart_tx,
    output wire led_n
);
    // Hold the design in reset after configuration. The board button is
    // active-high according to the official Sipeed UART example.
`ifdef SIMULATION
    localparam [25:0] RESET_HOLD_CYCLES = 26'd64;
    localparam [27:0] REBOOT_INTERVAL_CYCLES = {28{1'b1}};
`else
    // Hold the processor for about 1.34 s after configuration so the USB
    // UART can enumerate before the first one-shot firmware message.
    localparam [25:0] RESET_HOLD_CYCLES = 26'h3ffffff;
    localparam [27:0] REBOOT_INTERVAL_CYCLES = 28'd199_999_999;
`endif
    reg [25:0] power_on_count = 26'b0;
    reg [27:0] run_counter = 28'b0;
    wire reset_count_done = power_on_count == RESET_HOLD_CYCLES;
    wire periodic_reboot = run_counter == REBOOT_INTERVAL_CYCLES;
    always @(posedge clk) begin
        if (reset_button || periodic_reboot)
            power_on_count <= 26'b0;
        else if (!reset_count_done)
            power_on_count <= power_on_count + 1'b1;
    end
    wire rst_n = !reset_button && reset_count_done && !periodic_reboot;
    always @(posedge clk) begin
        if (!rst_n)
            run_counter <= 28'b0;
        else
            run_counter <= run_counter + 1'b1;
    end

    wire [7:0] gpio_out;
    wire halted;
    wire [2:0] fault;
    wire memory_initialized;
    reg [24:0] heartbeat;

    always @(posedge clk) begin
        if (!rst_n)
            heartbeat <= 25'b0;
        else
            heartbeat <= heartbeat + 1'b1;
    end

    rv32e_fpga_soc #(
        .CLK_HZ(50_000_000),
        .BAUD(115_200)
    ) soc (
        .clk(clk),
        .rst_n(rst_n),
        .uart_in(uart_rx),
        .gpio_in(8'b0),
        .gpio_out(gpio_out),
        .uart_out(uart_tx),
        .halted(halted),
        .fault(fault),
        .memory_initialized(memory_initialized)
    );

    // The onboard LED is active-low. It blinks while running and becomes
    // continuously illuminated after the CPU halts at the firmware EBREAK.
    assign led_n = ~(halted || heartbeat[24]);
    wire unused = memory_initialized;
endmodule
