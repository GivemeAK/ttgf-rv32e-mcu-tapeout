`timescale 1ns/1ps
`default_nettype none

module qspi_fault_tb;
    localparam real CLK_PERIOD_NS = 20.0;
    localparam real BIT_NS = 1_000_000_000.0 / 115_200.0;

    reg clk = 1'b0;
    reg reset_button = 1'b1;
    reg uart_input = 1'b1;
    wire uart_tx;
    wire led_n;

    always #(CLK_PERIOD_NS / 2.0) clk = !clk;

    tang_primer_25k_top dut (
        .clk(clk),
        .reset_button(reset_button),
        .uart_rx(uart_input),
        .uart_tx(uart_tx),
        .led_n(led_n)
    );

    reg [159:0] received = 160'b0;
    reg [159:0] expected_fail;
    integer character_count = 0;
    reg [7:0] character;
    integer bit_index;

    initial begin
        expected_fail = {"RV32E SELFTEST FAIL", 8'h0a};

        if ($test$plusargs("flash-blank")) begin
            force dut.soc.qspi_fault_mode = 3'b001;
        end else if ($test$plusargs("ram-stuck")) begin
            force dut.soc.qspi_fault_mode = 3'b110;
        end else begin
            $fatal(1, "Select +flash-blank or +ram-stuck");
        end

        repeat (30) @(posedge clk);
        reset_button = 1'b0;

        if ($test$plusargs("flash-blank")) begin
            wait (dut.soc.halted);
            repeat (4) @(posedge clk);
            if (dut.soc.fault !== 3'd1 || dut.soc.core.pc !== 32'b0)
                $fatal(1, "Blank Flash diagnosis mismatch: fault=%0d pc=%h",
                       dut.soc.fault, dut.soc.core.pc);
            if (character_count != 0)
                $fatal(1, "Blank Flash unexpectedly produced UART output");
            $display("QSPI fault test PASS: blank Flash -> fault 1 at PC 0");
        end else begin
            wait (received == expected_fail || dut.soc.halted);
            if (received !== expected_fail)
                $fatal(1, "Stuck PSRAM diagnosis mismatch: %s", received);
            $display("QSPI fault test PASS: stuck PSRAM -> explicit FAIL message");
        end

        $finish;
    end

    always @(negedge uart_tx) begin
        #(BIT_NS * 1.5);
        for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
            character[bit_index] = uart_tx;
            #BIT_NS;
        end
        if (uart_tx !== 1'b1)
            $fatal(1, "Invalid UART stop bit");
        received = {received[151:0], character};
        character_count = character_count + 1;
    end

    initial begin
        #20_000_000;
        $fatal(1, "QSPI fault test timed out");
    end
endmodule

`default_nettype wire
