`timescale 1ns/1ps
`default_nettype none

module soc_tb;
    localparam BIT_NS = 8625;
    reg clk = 0;
    always #62.5 clk = !clk;
    reg rst_n = 0, ena = 0;
    reg [7:0] ui_in = 8'b0000_1000;
    wire [7:0] uo_out, uio_out, uio_oe;
    wire uart_rx = ui_in[3];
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

    tt_um_sherlock_rv32e dut (
        .clk(clk), .rst_n(rst_n), .ena(ena), .ui_in(ui_in),
        .uo_out(uo_out), .uio_in(uio_in), .uio_out(uio_out), .uio_oe(uio_oe)
    );

    reg [7:0] flash [0:65535];
    reg [7:0] ram [0:8388607];
    reg selected_flash;
    reg [7:0] command;
    reg [23:0] address;
    reg [7:0] data_byte;
    integer edges, header, data_count;
    integer psram_reset_stage = 0;
    realtime boot_start;
    realtime selected_at, max_ram_select = 0;
    integer flash_reads = 0, ram_reads = 0, ram_writes = 0;
    integer stress_iteration;
    integer stress_delay;
    reg irq_priority_mode;
    reg uart_stress_mode;
    integer expected_characters;
    reg [159:0] expected_text;
    reg latency_armed = 0;
    reg previous_rx_available = 0;
    integer latency_cycle = 0;
    integer latency_start_cycle = -1;
    integer measured_uart_latency = -1;
    integer trace_cycle = 0;
    integer debug_select;
    always @(negedge rst_n) begin
        psram_reset_stage = 0;
        selected_flash = 0;
        edges = 0;
        chip_driving = 0;
    end
    function automatic integer ram_index(input [23:0] a);
        if (a < 24'h800000) ram_index = a;
        else begin
            $fatal(1, "Unexpected PSRAM address %h", a);
            ram_index = 0;
        end
    endfunction
    function automatic [31:0] ram_word(input integer a);
        ram_word = {
            ram[a + 3],
            ram[a + 2],
            ram[a + 1],
            ram[a + 0]
        };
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
                    8'heb: begin
                        if (psram_reset_stage != 2) $fatal(1, "Read before PSRAM reset");
                        header = 20;
                        data_count = selected_flash ? 16 : 8;
                        if (selected_flash) flash_reads = flash_reads + 1;
                        else ram_reads = ram_reads + 1;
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
        end else if (edges < 14) begin
            if (oe !== 4'hf) $fatal(1, "Address must use all four data pins");
            address = {address[19:0], dq};
        end else if (selected_flash && edges < 16) begin
            if (oe !== 4'hf || dq !== 4'hf) $fatal(1, "Expected Flash mode FFh");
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
            (selected_flash ? (edges != header + 8 && edges != header + 16) :
             command == 8'h38 ? (edges < header + 2 || edges > header + 8 ||
                                  (edges - header) % 2 != 0) :
             edges != header + data_count))
            $fatal(1, "Wrong QSPI edge count: %0d command=%02x header=%0d",
                   edges, command, header);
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
        ui_in[3] = 1'b0;
        #BIT_NS;
        for (integer bit_num = 0; bit_num < 8; bit_num = bit_num + 1) begin
            ui_in[3] = data[bit_num];
            #BIT_NS;
        end
        ui_in[3] = 1'b1;
        #BIT_NS;
    endtask

    initial begin
        if ($test$plusargs("irq")) begin
            wait (rst_n && uo_out[0]);
            send_uart(8'h5a);
        end else if ($test$plusargs("irq-priority")) begin
            wait (rst_n && uo_out[3:0] == 4'd2);
            send_uart(8'h5a);
        end else if ($test$plusargs("uart-stress")) begin
            wait (rst_n && uo_out[3:0] == 4'd1);
            for (integer byte_num = 0; byte_num < 6; byte_num = byte_num + 1)
                send_uart(8'h11 * (byte_num + 1));
            wait (uo_out[3:0] == 4'd2);
            send_uart(8'ha5);
        end else if ($test$plusargs("peripherals")) begin
            wait (rst_n);
            #1000;
            for (integer byte_num = 0; byte_num < 5; byte_num = byte_num + 1)
                send_uart(8'ha1 + 8'(byte_num));
        end
    end

`ifndef GL_TEST
    always @(posedge clk) begin
        latency_cycle = latency_cycle + 1;
        trace_cycle = trace_cycle + 1;
        if ($test$plusargs("freertos-trace") && trace_cycle % 50000 == 0)
            $display(
                     "rtos trace cycle=%0d pc=%h state=%0d sp=%h tick=%0d mie=%0b sent=%0d recv=%0d done=%0d/%0d failed=%0d tick_count=%0d",
                     trace_cycle, dut.mcu.core.pc, dut.mcu.core.state,
                     dut.mcu.core.registers[2], dut.mcu.timer_pending,
                     dut.mcu.core.global_ie,
                     ram_word(32'h30),
                     ram_word(32'h2c),
                     ram_word(32'h20),
                     ram_word(32'h10),
                     ram_word(32'h18),
                     ram_word(32'h108));
        if (uart_stress_mode && !latency_armed && uo_out[3:0] == 4'd2)
            latency_armed = 1;
        if (latency_armed && dut.mcu.rx_available && !previous_rx_available)
            latency_start_cycle = latency_cycle;
        if (latency_start_cycle >= 0 && measured_uart_latency < 0 &&
            dut.mcu.core.state == 3'd0 && dut.mcu.core.pc == 32'h10)
            measured_uart_latency = latency_cycle - latency_start_cycle;
        previous_rx_available <= latency_armed && dut.mcu.rx_available;
    end
`endif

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
        irq_priority_mode = $test$plusargs("irq-priority");
        uart_stress_mode = $test$plusargs("uart-stress");
        if (irq_priority_mode) begin
            expected_characters = 18;
            expected_text = {"IRQ PRIORITY PASS", 8'h0a};
        end else if (uart_stress_mode) begin
            expected_characters = 17;
            expected_text = {"UART STRESS PASS", 8'h0a};
        end else if ($test$plusargs("freertos")) begin
            expected_characters = 20;
            expected_text = {"RV32E FREERTOS PASS", 8'h0a};
        end else begin
            expected_characters = 20;
            expected_text = {"RV32E SELFTEST PASS", 8'h0a};
        end

        if (!$value$plusargs("image=%s", image)) $fatal(1, "Missing Flash image");
        if (!$value$plusargs("size=%d", image_size) || image_size < 1 || image_size > 65536)
            $fatal(1, "Invalid Flash image size");
        for (i = 0; i < 65536; i = i + 1) flash[i] = 8'hff;
        for (i = 0; i < 8388608; i = i + 1) ram[i] = 8'ha7;
        $readmemh(image, flash, 0, image_size - 1);
        repeat (4) @(negedge clk);
        if (uio_oe !== 0) $fatal(1, "Bus driven while deselected");
        ena = 1;
        repeat (4) @(negedge clk);
        if (uio_oe !== 0) $fatal(1, "Bus driven in reset");

`ifndef GL_TEST
        if ($test$plusargs("reset-stress")) begin
            for (stress_iteration = 0; stress_iteration < 32;
                 stress_iteration = stress_iteration + 1) begin
                @(negedge clk);
                rst_n = 1;
                wait (dut.mcu.memory.state != 3'd0);
                stress_delay = $urandom_range(0, 12);
                repeat (stress_delay) @(negedge clk);
                rst_n = 0;
                repeat ($urandom_range(1, 4)) @(negedge clk);
                if (uio_oe !== 0)
                    $fatal(1, "QSPI pins not released by reset stress %0d",
                           stress_iteration);
            end
            @(negedge clk);
        end
`endif

        rst_n = 1;
        boot_start = $realtime;
        repeat (1900) @(negedge clk);
        if (psram_reset_stage != 0 || flash_reads != 0 || ram_reads != 0 || ram_writes != 0)
            $fatal(1, "Memory accessed before power-up wait");
`ifndef GL_TEST
        if ($test$plusargs("freertos")) begin
            wait ((uo_out[3:0] & 4'b0011) == 4'b0011);
            #1;
            if (uo_out[2] !== 1'b0 || uo_out[3] !== 1'b1 ||
                uo_out[6] !== 1'b0)
                $fatal(
                    1,
                    "FreeRTOS status failed: gpio=%b fault=%0d pc=%h",
                    uo_out[3:0],
                    dut.mcu.core.fault,
                    dut.mcu.core.pc
                );
            $display(
                "RV32E FreeRTOS task, queue, timer, and stack-check PASS at %0t ns",
                $time
            );
            $finish;
        end
`endif
        wait (halted);
        if ($test$plusargs("memory-benchmark")) begin
            if (ram_word(32'h700) == 32'hdead0001)
                $fatal(1, "PSRAM store benchmark data mismatch");
            if (ram_word(32'h700) == 0)
                $fatal(1, "PSRAM store benchmark did not record a duration");
            $display(
                "PSRAM store benchmark PASS: 64 words in %0d cycles",
                ram_word(32'h700)
            );
            $display("Benchmark traffic: %0d Flash reads, %0d PSRAM reads, %0d PSRAM writes",
                     flash_reads, ram_reads, ram_writes);
            $finish;
        end
        $display("Boot to first UART byte: %0.0f cycles", (first_uart_edge - boot_start) / 125.0);
        $display("Boot to halt: %0.0f cycles", ($realtime - boot_start) / 125.0);
        repeat (2) @(negedge clk);
        if (uo_out[6] !== 1'b1 || character_count != expected_characters ||
            output_text !== expected_text)
`ifdef GL_TEST
            $fatal(1, "Bad UART or halt status: %s", output_text);
`else
            $fatal(1,
                   "Bad UART or halt status: %s fault=%0d halted=%0d pc=%h failed=%02x rx=%02x irqs=%02x",
                   output_text, uo_out[1], uo_out[5], dut.mcu.core.pc,
                   ram[0], ram[4], ram[8]);
`endif
        if (flash_reads == 0 || ram_reads == 0 || ram_writes == 0)
            $fatal(1, "One or more QSPI paths not exercised");
        $display("QSPI cold boot PASS: %s", output_text);
        $display("Flash quad reads: %0d; PSRAM quad reads: %0d; PSRAM quad writes: %0d",
                 flash_reads, ram_reads, ram_writes);
        $display("Longest PSRAM CE# low pulse: %.3f ns", max_ram_select);

`ifndef GL_TEST
        ui_in[7] = 1'b1;
        for (debug_select = 0; debug_select < 7; debug_select = debug_select + 1) begin
            ui_in[6:4] = debug_select[2:0];
            #1;
            case (debug_select)
                0: if (uo_out !== dut.mcu.debug_pc[7:0])
                    $fatal(1, "Debug view PC byte 0 mismatch");
                1: if (uo_out !== dut.mcu.debug_pc[15:8])
                    $fatal(1, "Debug view PC byte 1 mismatch");
                2: if (uo_out !== dut.mcu.debug_pc[23:16])
                    $fatal(1, "Debug view PC byte 2 mismatch");
                3: if (uo_out !== dut.mcu.debug_instruction[7:0])
                    $fatal(1, "Debug view instruction byte 0 mismatch");
                4: if (uo_out !== dut.mcu.debug_instruction[15:8])
                    $fatal(1, "Debug view instruction byte 1 mismatch");
                5: if (uo_out !== dut.mcu.debug_memory_address[7:0])
                    $fatal(1, "Debug view address byte 0 mismatch");
                default: if (uo_out !== dut.mcu.debug_memory_address[15:8])
                    $fatal(1, "Debug view address byte 1 mismatch");
            endcase
        end
        ui_in[6:4] = 3'd7;
        #1;
        if (uo_out !== {halted, |dut.mcu.fault, dut.mcu.fault, dut.mcu.debug_state})
            $fatal(1, "Debug view status byte mismatch");
        ui_in[7] = 1'b0;
        ui_in[6:4] = 3'b0;
        $display("Debug view pin mux PASS");
`endif
`ifndef GL_TEST
        if (uart_stress_mode) begin
            if (measured_uart_latency < 0 || measured_uart_latency > 32)
                $fatal(1, "UART interrupt latency invalid: %0d cycles",
                       measured_uart_latency);
            $display("UART available-to-handler latency: %0d clocks", measured_uart_latency);
        end
`endif
        rst_n = 0;
        repeat (2) @(negedge clk);
        if (uio_oe !== 0) $fatal(1, "Bus not released on reset");
        $finish;
    end
    initial begin
        if ($test$plusargs("freertos"))
            #500_000_000;
        else
            #100_000_000;
`ifdef GL_TEST
        $fatal(1, "Firmware simulation timed out");
`else
        $fatal(1, "Firmware simulation timed out pc=%h state=%0d fault=%0d",
               dut.mcu.core.pc, dut.mcu.core.state, dut.mcu.core.fault);
`endif
    end
endmodule
