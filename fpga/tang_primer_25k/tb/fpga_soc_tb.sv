`timescale 1ns/1ps
`default_nettype none

module fpga_soc_tb;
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

    reg [159:0] received;
    reg [159:0] expected;
    integer expected_count;
    reg [7:0] character;
    integer character_count = 0;
    integer bit_index;

    task automatic send_uart(input [7:0] value);
        integer index;
        begin
            @(negedge clk);
            uart_input = 1'b0;
            #BIT_NS;
            for (index = 0; index < 8; index = index + 1) begin
                uart_input = value[index];
                #BIT_NS;
            end
            uart_input = 1'b1;
            #BIT_NS;
        end
    endtask

    initial begin
        if ($test$plusargs("irq")) begin
            wait (dut.soc.gpio_out[0]);
            send_uart(8'h5a);
        end
    end

    initial begin
        if ($test$plusargs("post")) begin
            expected = {"FRDBSBOOT POST PASS", 8'h0a};
            expected_count = 20;
        end else if ($test$plusargs("ram")) begin
            expected = {"FPGA RAM TEST PASS", 8'h0a};
            expected_count = 19;
        end else begin
            expected = {"RV32E SELFTEST PASS", 8'h0a};
            expected_count = 20;
        end

        repeat (30) @(posedge clk);
        reset_button = 1'b0;

        @(negedge uart_tx);
        #(BIT_NS * 1.5);
        for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
            character[bit_index] = uart_tx;
            #BIT_NS;
        end
        if (uart_tx !== 1'b1)
            $fatal(1, "UART stop bit was low");

        received = {152'b0, character};
        character_count = 1;
        while (character != 8'h0a && character_count < expected_count) begin
            @(negedge uart_tx);
            #(BIT_NS * 1.5);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                character[bit_index] = uart_tx;
                #BIT_NS;
            end
            if (uart_tx !== 1'b1)
                $fatal(1, "UART stop bit was low");
            received = {received[151:0], character};
            character_count = character_count + 1;
        end

        if (character_count != expected_count || received !== expected)
            $fatal(1, "Unexpected UART text: %s", received);

        wait (dut.soc.halted);
        if (dut.soc.fault !== 3'd5)
            $fatal(1, "Expected EBREAK fault 5, got %0d", dut.soc.fault);
        $display("FPGA SoC simulation PASS: %s", received[159:0]);
        $finish;
    end

    initial begin
        #200_000_000;
        $fatal(1, "FPGA SoC simulation timed out");
    end
endmodule
