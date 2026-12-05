`timescale 1ns/1ps
`default_nettype none

module soc_tb;
    // Match the submitted top-level clock and its rounded UART divider.
    localparam BIT_NS = 8750;
    reg clk = 0;
    always #125 clk = !clk;
    reg rst_n = 0;
    reg ena = 0;
    wire [7:0] uo_out, uio_out, uio_oe;
    wire uart_out, ram_cs_n, ram_sck, ram_mosi, ram_drive, halted;
    reg ram_miso = 0;
    assign uart_out = uio_out[4];
    assign halted = uio_out[5];
    assign ram_drive = &uio_oe[2:0];
    assign ram_cs_n = uio_oe[0] ? uio_out[0] : 1'b1;
    assign ram_sck = uio_oe[1] ? uio_out[1] : 1'b0;
    assign ram_mosi = uio_out[2];
`ifdef GL_TEST
    supply1 vdd;
    supply0 vss;
`endif
    tt_um_sherlock_rv32e dut (
`ifdef GL_TEST
        .VPWR(vdd), .VGND(vss),
`endif
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .ui_in(8'b0), .uo_out(uo_out),
        .uio_in({4'b0, ram_miso, 3'b0}), .uio_out(uio_out), .uio_oe(uio_oe)
    );

    reg [7:0] mem [0:65535];
    reg [7:0] opcode, shift;
    reg [15:0] pointer;
    integer bit_count;
    integer spi_transactions = 0;
    realtime started_at;
    always @(negedge ram_cs_n) begin
        if (rst_n) spi_transactions = spi_transactions + 1;
        bit_count = 0;
        opcode = 0;
        shift = 0;
        pointer = 0;
    end
    always @(posedge ram_sck) begin
        if (ram_cs_n) $fatal(1, "SPI clock while deselected");
        shift = {shift[6:0], ram_mosi};
        bit_count = bit_count + 1;
        if (bit_count == 8) begin
            opcode = shift;
            if (opcode != 8'h02 && opcode != 8'h03) $fatal(1, "Unexpected SPI opcode");
        end else if (bit_count == 16) pointer[15:8] = shift;
        else if (bit_count == 24) pointer[7:0] = shift;
        else if (bit_count > 24 && bit_count % 8 == 0) begin
            if (opcode == 8'h02) mem[pointer] = shift;
            pointer = pointer + 1'b1;
        end
    end
    always @(negedge ram_sck) begin
        if (bit_count >= 24 && opcode == 8'h03)
            ram_miso <= #30 mem[pointer][7 - (bit_count % 8)];
    end

    reg [159:0] output_text = 0;
    integer character_count = 0;
    reg [7:0] character;
    integer bit_index;
    initial begin
        wait (rst_n);
        forever begin
            @(negedge uart_out);
            #(BIT_NS + BIT_NS/2);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                character[bit_index] = uart_out;
                #BIT_NS;
            end
            if (uart_out !== 1) $fatal(1, "Invalid UART stop bit");
            output_text = {output_text[151:0], character};
            character_count = character_count + 1;
        end
    end

    string image;
    integer i, image_size;
    initial begin
        if (!$value$plusargs("image=%s", image)) $fatal(1, "Missing firmware image");
        if ($test$plusargs("trace")) begin
            $dumpfile("build/audit-spi.vcd");
            $dumpvars(1, soc_tb);
        end
        if (!$value$plusargs("size=%d", image_size) || image_size < 1 || image_size > 65536)
            $fatal(1, "Invalid firmware size");
        for (i = 0; i < 65536; i = i + 1) mem[i] = 8'ha7;
        $readmemh(image, mem, 0, image_size - 1);
        repeat (4) @(negedge clk);
        if (uio_oe !== 0) $fatal(1, "Tile drives pins while deselected");
        ena = 1;
        repeat (2) @(negedge clk);
        if (uio_oe !== 8'h70 || ram_drive !== 0)
            $fatal(1, "SPI outputs enabled during reset");
        rst_n = 1;
        started_at = $realtime;
        #10;
        if (uio_oe !== 8'h77) $fatal(1, "Wrong pin directions after reset release");
        wait (halted);
        $display("BENCH: %0.0f cycles, %0d SPI transactions",
                 ($realtime - started_at) / 250.0, spi_transactions);
        $display("UART: %s", output_text);
        if (uio_out[6] !== 1'b1 || character_count != 20 ||
            output_text !== {"RV32E SELFTEST PASS", 8'h0a})
            $fatal(1, "Firmware self-test failed");
        @(negedge clk);
        rst_n = 0;
        #10;
        if (uio_oe !== 8'h70) $fatal(1, "SPI outputs retained ownership on reset");
        $display("MCU SPI RAM / C firmware / UART integration PASS");
        $finish;
    end
    initial begin
        #100_000_000;
        $fatal(1, "Firmware simulation timed out");
    end
endmodule
