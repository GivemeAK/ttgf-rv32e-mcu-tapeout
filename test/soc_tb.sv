`timescale 1ns/1ps
`default_nettype none

module soc_tb;
    localparam BIT_NS = 80;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst_n = 0;
    wire [7:0] gpio_in = 0;
    wire [7:0] gpio_out;
    wire uart_out, ram_cs_n, ram_sck, ram_mosi, ram_drive, halted;
    wire [2:0] fault;
    reg ram_miso = 0;
    rv32e_mcu #(.CLK_HZ(100_000_000), .BAUD(12_500_000)) dut (.*);

    reg [7:0] mem [0:65535];
    reg [7:0] opcode, shift;
    reg [15:0] pointer;
    integer bit_count;
    always @(negedge ram_cs_n) begin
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
            ram_miso = mem[pointer][7 - (bit_count % 8)];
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
        if (!$value$plusargs("size=%d", image_size) || image_size < 1 || image_size > 65536)
            $fatal(1, "Invalid firmware size");
        for (i = 0; i < 65536; i = i + 1) mem[i] = 8'ha7;
        $readmemh(image, mem, 0, image_size - 1);
        repeat (4) @(negedge clk);
        if (ram_drive !== 0) $fatal(1, "SPI outputs enabled during reset");
        rst_n = 1;
        wait (halted);
        $display("UART: %s", output_text);
        if (fault !== 5 || character_count != 20 || output_text !== {"RV32E SELFTEST PASS", 8'h0a})
            $fatal(1, "Firmware self-test failed, fault=%d", fault);
        $display("MCU SPI RAM / C firmware / UART integration PASS");
        $finish;
    end
    initial begin
        #10_000_000;
        $fatal(1, "Firmware simulation timed out");
    end
endmodule
