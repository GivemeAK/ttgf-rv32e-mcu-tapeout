`timescale 1ns/1ps
`default_nettype none

module soc_tb;
    localparam BIT_NS = 8625;
    reg clk = 0;
    always #62.5 clk = !clk;
    reg rst_n = 0, ena = 0;
    wire [7:0] uo_out, uio_out, uio_oe;
    reg uart_rx = 1;
    wire uart_out = uo_out[4];
    wire halted = uo_out[5];
    wire flash_cs_n = uio_oe[0] ? uio_out[0] : 1'b1;
    wire ram_cs_n = uio_oe[6] ? uio_out[6] : 1'b1;
    wire sck = uio_oe[3] && uio_out[3];
    wire [3:0] oe = {uio_oe[5:4], uio_oe[2:1]};
    wire [3:0] dq = {uio_out[5:4], uio_out[2:1]};
    reg [3:0] chip_data;
    reg chip_driving = 0;
    wire [7:0] uio_in = chip_driving ?
        {2'b00, chip_data[3:2], 1'b0, chip_data[1:0], 1'b0} : 8'h00;

`ifdef GL_TEST
    supply1 vdd;
    supply0 vss;
`endif
    tt_um_sherlock_rv32e dut (
`ifdef GL_TEST
        .VPWR(vdd), .VGND(vss),
`endif
        .clk(clk), .rst_n(rst_n), .ena(ena), .ui_in({4'b0, uart_rx, 3'b0}),
        .uo_out(uo_out), .uio_in(uio_in), .uio_out(uio_out), .uio_oe(uio_oe)
    );

    reg [7:0] flash [0:65535];
    reg [7:0] ram [0:8191];
    reg selected_flash;
    reg [7:0] command;
    reg [23:0] address;
    reg [7:0] data_byte;
    integer edges, header, data_count;
    integer psram_reset_stage = 0;
    realtime boot_start;
    realtime selected_at, max_ram_select = 0;
    integer flash_reads = 0, ram_reads = 0, ram_writes = 0;
    function automatic integer ram_index(input [23:0] a);
        if (a < 4096) ram_index = {20'd0, a[11:0]};
        else if (a >= 24'h7ff000 && a < 24'h800000)
            ram_index = 4096 + {20'd0, a[11:0]};
        else begin
            $fatal(1, "Unexpected PSRAM address %h", a);
            ram_index = 0;
        end
    endfunction
    always @(negedge flash_cs_n or negedge ram_cs_n) begin
        if (flash_cs_n === ram_cs_n) $fatal(1, "Multiple QSPI devices selected");
        selected_flash = !flash_cs_n;
        selected_at = $realtime;
        edges = 0;
        address = 0;
        command = 0;
        data_byte = 0;
    end
    always @(posedge sck) begin
        if (uio_oe[7] !== 1'b1 || uio_out[7] !== 1'b1)
            $fatal(1, "PSRAM B must stay deselected");
        if (flash_cs_n && ram_cs_n) $fatal(1, "Clock without chip select");
        if (edges < 8) begin
            if (oe !== 4'h1) $fatal(1, "Command must use IO0");
            command = {command[6:0], dq[0]};
            if (edges == 7) begin
                case (command)
                    8'h66, 8'h99: begin
                        if (selected_flash || (command == 8'h66 ? psram_reset_stage != 0 : psram_reset_stage != 1))
                            $fatal(1, "Wrong PSRAM reset sequence");
                        header = 8;
                        data_count = 0;
                        psram_reset_stage = psram_reset_stage + 1;
                    end
                    8'h6b: begin
                        if (psram_reset_stage != 2) $fatal(1, "CPU started before PSRAM reset");
                        if (!selected_flash) $fatal(1, "Flash opcode on RAM");
                        header = 40;
                        data_count = 32;
                        flash_reads = flash_reads + 1;
                    end
                    8'heb: begin
                        if (selected_flash) $fatal(1, "RAM opcode on Flash");
                        header = 20;
                        data_count = 8;
                        ram_reads = ram_reads + 1;
                    end
                    8'h38: begin
                        if (selected_flash) $fatal(1, "Write to Flash");
                        header = 14;
                        data_count = 2;
                        ram_writes = ram_writes + 1;
                    end
                    default: $fatal(1, "Unexpected opcode %h", command);
                endcase
            end
        end else if (edges < (selected_flash ? 32 : 14)) begin
            if (oe !== (selected_flash ? 4'h1 : 4'hf)) $fatal(1, "Wrong address width");
            address = selected_flash ? {address[22:0], dq[0]} :
                                       {address[19:0], dq};
        end else if (edges < header || command != 8'h38) begin
            if (oe !== 0) $fatal(1, "ASIC drives QSPI during read turnaround");
        end else begin
            if (oe !== 4'hf) $fatal(1, "Write must use four data pins");
            data_byte = {data_byte[3:0], dq};
            if ((edges - header) % 2 == 1)
                ram[ram_index(address + (edges - header) / 2)] = data_byte;
        end
        edges = edges + 1;
    end
    integer offset;
    reg [7:0] outgoing;
    always @(negedge sck) begin
        if ((!flash_cs_n || !ram_cs_n) && command != 8'h38 &&
            edges >= header && edges < header + data_count) begin
            offset = edges - header;
            if (selected_flash && (address + offset / 2 >= 65536))
                $fatal(1, "Unexpected Flash address");
            outgoing = selected_flash ? flash[address + offset / 2] :
                                       ram[ram_index(address + offset / 2)];
            chip_data <= #20 offset[0] ? outgoing[3:0] : outgoing[7:4];
            chip_driving <= #20 1;
        end
    end
    always @(posedge flash_cs_n or posedge ram_cs_n) begin
        if (rst_n && edges > 0 &&
            (selected_flash ? (edges != header + 8 && edges != header + 32) :
             command == 8'h38 ? (edges < header + 2 || edges > header + 8 ||
                                  (edges - header) % 2 != 0) :
             edges != header + data_count))
            $fatal(1, "Wrong QSPI edge count: %0d", edges);
        if (rst_n && edges > 0 && !selected_flash) begin
            if ($realtime - selected_at > max_ram_select)
                max_ram_select = $realtime - selected_at;
            if (max_ram_select > 8000) $fatal(1, "PSRAM CE# exceeded 8 us");
        end
        chip_driving <= 0;
    end
    always @(oe or chip_driving)
        if (chip_driving && oe != 0) $fatal(1, "QSPI contention");

    task automatic send_uart(input [7:0] data);
        uart_rx = 0;
        #BIT_NS;
        for (integer bit_num = 0; bit_num < 8; bit_num = bit_num + 1) begin
            uart_rx = data[bit_num];
            #BIT_NS;
        end
        uart_rx = 1;
        #BIT_NS;
    endtask

    initial begin
        if ($test$plusargs("peripherals")) begin
            wait (rst_n);
            #1000;
            for (integer byte_num = 0; byte_num < 5; byte_num = byte_num + 1)
                send_uart(8'ha1 + 8'(byte_num));
        end
    end

    reg [159:0] output_text = 0;
    realtime first_uart_edge;
    integer character_count = 0;
    reg [7:0] character;
    integer bit_index;
    initial begin
        wait (flash_reads == 1);
        forever begin
            @(negedge uart_out);
            if (character_count == 0) first_uart_edge = $realtime;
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
    integer image_size, i;
    initial begin
        if (!$value$plusargs("image=%s", image)) $fatal(1, "Missing Flash image");
        if (!$value$plusargs("size=%d", image_size) || image_size < 1 || image_size > 65536)
            $fatal(1, "Invalid Flash image size");
        for (i = 0; i < 65536; i = i + 1) flash[i] = 8'hff;
        for (i = 0; i < 8192; i = i + 1) ram[i] = 8'ha7;
        $readmemh(image, flash, 0, image_size - 1);
        repeat (4) @(negedge clk);
        if (uio_oe !== 0) $fatal(1, "Bus driven while deselected");
        ena = 1;
        repeat (4) @(negedge clk);
        if (uio_oe !== 0) $fatal(1, "Bus driven in reset");
        rst_n = 1;
        boot_start = $realtime;
        repeat (1900) @(negedge clk);
        if (psram_reset_stage != 0 || flash_reads != 0 || ram_reads != 0 || ram_writes != 0)
            $fatal(1, "Memory accessed before power-up wait");
        wait (halted);
        $display("Boot to first UART byte: %0.0f cycles", (first_uart_edge - boot_start) / 125.0);
        $display("Boot to halt: %0.0f cycles", ($realtime - boot_start) / 125.0);
        repeat (2) @(negedge clk);
        if (uo_out[6] !== 1'b1 || character_count != 20 ||
            output_text !== {"RV32E SELFTEST PASS", 8'h0a})
            $fatal(1, "Bad UART or halt status: %s", output_text);
        if (flash_reads == 0 || ram_reads == 0 || ram_writes == 0)
            $fatal(1, "One or more QSPI paths not exercised");
        $display("QSPI cold boot PASS: %s", output_text);
        $display("Flash quad reads: %0d; PSRAM quad reads: %0d; PSRAM quad writes: %0d",
                 flash_reads, ram_reads, ram_writes);
        $display("Longest PSRAM CE# low pulse: %.3f ns", max_ram_select);
        rst_n = 0;
        repeat (2) @(negedge clk);
        if (uio_oe !== 0) $fatal(1, "Bus not released on reset");
        $finish;
    end
    initial begin
        #100_000_000;
        $fatal(1, "Firmware simulation timed out");
    end
endmodule
