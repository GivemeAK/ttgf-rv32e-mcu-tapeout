`timescale 1ns/1ps
`default_nettype none

module debug_halt_tb;
    reg clk = 1'b0;
    always #5 clk = !clk;

    reg rst_n = 1'b0;
    reg debug_halt_request = 1'b0;
    wire valid, instruction_fetch, halted;
    wire [31:0] addr, write_data;
    wire [3:0] write_mask;
    wire [2:0] fault;
    wire ready = valid;
    wire error = 1'b0;
    wire [31:0] read_data = 32'h00000013;

    rv32e_core dut (
        .clk(clk),
        .rst_n(rst_n),
        .timer_irq(1'b0),
        .uart_irq(1'b0),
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

    reg [31:0] saved_pc;
    integer cycles;

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        wait (dut.state == 3'd5);
        @(negedge clk);
        debug_halt_request = 1'b1;
        wait (halted);

        if (fault != 0 || dut.state != 3'd6 || valid)
            $fatal(1, "CPU did not enter a clean debug halt");

        saved_pc = dut.pc;
        repeat (10) begin
            @(negedge clk);
            if (!halted || dut.state != 3'd6 || dut.pc != saved_pc)
                $fatal(1, "Debug-halted CPU state changed");
        end

        debug_halt_request = 1'b0;
        wait (!halted);
        if (dut.pc != saved_pc)
            $fatal(1, "CPU did not resume from the saved PC");

        cycles = 0;
        while (dut.pc == saved_pc && cycles < 100) begin
            @(negedge clk);
            cycles = cycles + 1;
        end
        if (cycles == 100)
            $fatal(1, "CPU did not resume after HALT_REQUEST was released");

        $display("Debug HALT_REQUEST boundary and resume PASS");
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "Debug halt test timed out");
    end
endmodule

`default_nettype wire
