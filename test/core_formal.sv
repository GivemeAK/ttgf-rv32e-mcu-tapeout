`default_nettype none

module core_formal (
    input wire clk
);
    reg [2:0] reset_count = 0;
    wire rst_n = reset_count >= 3'd2;
    reg timer_irq, uart_irq, debug_halt_request;
    reg ready, error;
    reg [31:0] read_data;
    wire valid, instruction_fetch;
    wire [31:0] addr, write_data;
    wire [3:0] write_mask;
    wire halted;
    wire [2:0] fault;

    rv32e_core dut (
        .clk(clk),
        .rst_n(rst_n),
        .timer_irq(timer_irq),
        .uart_irq(uart_irq),
        .debug_halt_request(debug_halt_request),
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

    reg previous_rst_n;
    reg previous_valid;
    reg previous_instruction_fetch;
    reg previous_ready;
    reg [31:0] previous_addr;
    reg [31:0] previous_write_data;
    reg [3:0] previous_write_mask;

    always @(posedge clk)
        if (reset_count < 3'd3)
            reset_count <= reset_count + 1'b1;

    always @(posedge clk) begin
        previous_rst_n <= rst_n;
        previous_valid <= valid;
        previous_instruction_fetch <= instruction_fetch;
        previous_ready <= ready;
        previous_addr <= addr;
        previous_write_data <= write_data;
        previous_write_mask <= write_mask;

        if (rst_n) begin
            assert (!instruction_fetch || write_mask == 4'b0000);

            if (valid)
                assert (addr[1:0] == 2'b00);

            if (previous_rst_n && previous_valid && !previous_ready) begin
                assert (valid);
                assert (addr == previous_addr);
                assert (write_mask == previous_write_mask);
                assert (write_data == previous_write_data);
                assert (instruction_fetch == previous_instruction_fetch);
            end
        end
    end
endmodule

`default_nettype wire
