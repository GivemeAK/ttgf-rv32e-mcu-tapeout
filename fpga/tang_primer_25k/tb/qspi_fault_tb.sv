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
    integer packet_index;
    reg [7:0] packet_checksum;

    initial begin
        expected_fail = {"PSRAM FAIL", 8'h0a};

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
            if (dut.soc.fault !== 3'd1 || dut.soc.debug_pc !== 32'b0)
                $fatal(1, "Blank Flash diagnosis mismatch: fault=%0d pc=%h",
                       dut.soc.fault, dut.soc.debug_pc);
            wait (character_count >= 16);
            if (received[127:120] !== 8'hA5 ||
                received[119:112] !== 8'h5A ||
                received[111:104] !== 8'h01 ||
                received[103:96]  !== 8'h01 ||
                received[95:88]   !== 8'h00 ||
                received[87:80]   !== 8'h00 ||
                received[79:72]   !== 8'h00 ||
                received[71:64]   !== 8'hFF ||
                received[63:56]   !== 8'hFF ||
                received[55:48]   !== 8'hFF ||
                received[47:40]   !== 8'hFF ||
                received[15:8]    !== 8'd4)
                $fatal(1, "Malformed post-mortem UART packet: %h", received[127:0]);
            packet_checksum = 8'b0;
            for (packet_index = 0; packet_index < 15; packet_index = packet_index + 1)
                packet_checksum =
                    packet_checksum ^ received[(15 - packet_index) * 8 +: 8];
            if (packet_checksum !== received[7:0])
                $fatal(1, "Bad post-mortem packet checksum");
            $display(
                "QSPI fault test PASS: blank Flash -> fault 1, PC 0, post-mortem packet"
            );
        end else begin
            wait (character_count >= 11);
            if (received[87:0] !== expected_fail[87:0])
                $fatal(
                    1,
                    "Stuck PSRAM diagnosis mismatch: received=%h expected=%h text=%s",
                    received,
                    expected_fail,
                    received
                );
            $display("QSPI fault test PASS: stuck PSRAM -> stackless PSRAM FAIL");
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
        $display(
            "QSPI fault timeout: pc=%h instruction=%h state=%0d fault=%0d halted=%b initialized=%b uart_bytes=%0d data=%h",
            dut.soc.debug_pc,
            dut.soc.debug_instruction,
            dut.soc.debug_state,
            dut.soc.fault,
            dut.soc.halted,
            dut.soc.memory_initialized,
            character_count,
            received
        );
        $fatal(1, "QSPI fault test timed out");
    end
endmodule

`default_nettype wire
