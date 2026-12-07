`timescale 1ns/1ps
`default_nettype none

module debug_halt_tb;
    reg clk = 1'b0;
    always #5 clk = !clk;

    reg rst_n = 1'b0;
    reg debug_halt_request = 1'b0;
    wire valid, instruction_fetch, halted;
    wire [31:0] addr, write_data, debug_pc, debug_instruction;
    wire [31:0] debug_memory_address;
    wire [3:0] write_mask;
    wire [2:0] fault, debug_state;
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
        .fault(fault),
        .debug_pc(debug_pc),
        .debug_instruction(debug_instruction),
        .debug_memory_address(debug_memory_address),
        .debug_state(debug_state)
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

        if (fault != 0 || debug_state != 3'd6 || valid)
            $fatal(1, "CPU did not enter a clean debug halt");

        saved_pc = debug_pc;
        repeat (10) begin
            @(negedge clk);
            if (!halted || debug_state != 3'd6 || debug_pc != saved_pc)
                $fatal(1, "Debug-halted CPU state changed");
        end

        debug_halt_request = 1'b0;
        wait (!halted);

        cycles = 0;
        while (debug_pc == saved_pc && cycles < 100) begin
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
