`timescale 1ns/1ps
`default_nettype none

module uart_rx_tb;
    localparam integer CLK_HZ = 1_000_000;
    localparam integer BAUD = 100_000;
    localparam integer BIT_CYCLES = CLK_HZ / BAUD;

    reg clk = 0;
    always #5 clk = !clk;

    reg rst_n = 0;
    reg serial_in = 1;
    reg pop = 0;
    reg clear_overrun = 0;
    wire [7:0] data;
    wire available;
    wire overrun;

    uart_rx #(
        .CLK_HZ(CLK_HZ),
        .BAUD(BAUD)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .serial_in(serial_in),
        .pop(pop),
        .clear_overrun(clear_overrun),
        .data(data),
        .available(available),
        .overrun(overrun)
    );

    task automatic send_byte(input [7:0] value);
        begin
            @(negedge clk);
            serial_in = 0;
            repeat (BIT_CYCLES) @(posedge clk);
            for (integer bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                serial_in = value[bit_index];
                repeat (BIT_CYCLES) @(posedge clk);
            end
            serial_in = 1;
            repeat (BIT_CYCLES) @(posedge clk);
        end
    endtask

    task automatic pop_expect(input [7:0] expected);
        begin
            if (!available || data !== expected)
                $fatal(1, "UART FIFO gave %02x available=%0d; expected %02x",
                       data, available, expected);
            @(negedge clk);
            pop = 1;
            @(negedge clk);
            pop = 0;
        end
    endtask

    task automatic pulse_clear_overrun;
        begin
            @(negedge clk);
            clear_overrun = 1;
            @(negedge clk);
            clear_overrun = 0;
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1;
        repeat (4) @(negedge clk);

        send_byte(8'h11);
        send_byte(8'h22);
        send_byte(8'h33);
        send_byte(8'h44);
        send_byte(8'h55);
        repeat (3) @(posedge clk);

        if (!available || overrun !== 1'b1 || dut.used != 3'd4)
            $fatal(1, "UART overrun was not reported with a full FIFO");

        pop_expect(8'h11);
        pop_expect(8'h22);
        pop_expect(8'h33);
        pop_expect(8'h44);
        repeat (2) @(posedge clk);
        if (available || dut.used != 0)
            $fatal(1, "UART FIFO did not drain");

        pulse_clear_overrun();
        repeat (2) @(posedge clk);
        if (overrun) $fatal(1, "UART overrun clear did not take effect");

        send_byte(8'ha5);
        repeat (3) @(posedge clk);
        if (!available || overrun || data !== 8'ha5)
            $fatal(1, "UART did not recover after overrun");

        @(negedge clk);
        serial_in = 0;
        repeat (BIT_CYCLES + 2) @(posedge clk);
        serial_in = 1;
        repeat (3) @(posedge clk);
        if (dut.state == 2'd0) $fatal(1, "UART did not enter an active receive frame");

        @(negedge clk);
        rst_n = 0;
        repeat (2) @(posedge clk);
        if (available || overrun || dut.used != 0 || dut.state != 0)
            $fatal(1, "UART state was not cleared by reset");
        @(negedge clk);
        rst_n = 1;
        serial_in = 1;
        repeat (4) @(posedge clk);
        if (available || overrun)
            $fatal(1, "UART did not remain idle after reset");

        send_byte(8'h3c);
        repeat (3) @(posedge clk);
        if (!available || data !== 8'h3c)
            $fatal(1, "UART failed to receive after mid-frame reset");

        $display("UART RX FIFO, overrun, and reset stress PASS");
        $finish;
    end

    initial begin
        #1_000_000;
        $fatal(1, "UART RX stress simulation timed out");
    end
endmodule

`default_nettype wire
