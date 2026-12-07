`timescale 1ns/1ps
`default_nettype none

module qspi_stress_tb;
    reg clk = 0;
    always #31.25 clk = !clk;

    reg rst_n = 0;
    reg valid = 0;
    reg flash = 0;
    reg instruction_fetch = 0;
    reg power_ready = 1;
    reg [23:0] addr = 0;
    reg [31:0] write_data = 0;
    reg [3:0] write_mask = 0;
    wire ready;
    wire initialized;
    wire [31:0] read_data;
    wire flash_cs_n;
    wire ram_cs_n;
    wire sck;
    reg [3:0] dq_in = 0;
    wire [3:0] dq_out;
    wire [3:0] dq_oe;

    qspi_memory #(.CLK_HZ(16_000_000), .SCK_HZ(4_000_000)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .valid(valid),
        .flash(flash),
        .instruction_fetch(instruction_fetch),
        .power_ready(power_ready),
        .addr(addr),
        .write_data(write_data),
        .write_mask(write_mask),
        .ready(ready),
        .initialized(initialized),
        .read_data(read_data),
        .flash_cs_n(flash_cs_n),
        .ram_cs_n(ram_cs_n),
        .sck(sck),
        .dq_in(dq_in),
        .dq_out(dq_out),
        .dq_oe(dq_oe)
    );

    reg [7:0] flash_mem [0:65535];
    reg [7:0] ram_mem [0:8191];
    reg active_flash;
    reg active_fetch;
    reg active_write;
    reg [23:0] active_addr;
    reg [3:0] active_mask;
    reg [5:0] read_nibble_count;
    reg [5:0] write_nibble_count;
    reg [7:0] write_capture;
    reg [2:0] write_byte_count;

    function automatic [2:0] first_lane(input [3:0] mask);
        begin
            if (mask[0])
                first_lane = 0;
            else if (mask[1])
                first_lane = 1;
            else if (mask[2])
                first_lane = 2;
            else
                first_lane = 3;
        end
    endfunction

    function automatic integer expected_write_nibbles(input [3:0] mask);
        begin
            if (mask == 4'b1111)
                expected_write_nibbles = 8;
            else if ((mask[3:2] == 2'b11) || (mask[1:0] == 2'b11))
                expected_write_nibbles = 4;
            else
                expected_write_nibbles = 2;
        end
    endfunction

    function automatic [7:0] memory_byte(
        input [23:0] byte_addr,
        input use_flash
    );
        begin
            if (use_flash) begin
                if (byte_addr >= 24'h010000)
                    $fatal(1, "Flash fetch crossed its 16 MiB boundary at %h", byte_addr);
                memory_byte = flash_mem[byte_addr[15:0]];
            end else begin
                if (byte_addr >= 24'h800000)
                    $fatal(1, "PSRAM access crossed its 8 MiB boundary at %h", byte_addr);
                memory_byte = ram_mem[byte_addr[12:0]];
            end
        end
    endfunction

    function automatic [3:0] response_nibble(input [5:0] nibble_index);
        reg [23:0] base_addr;
        reg [7:0] byte_value;
        begin
            base_addr = active_fetch ? {active_addr[23:3], 3'b000} :
                                      {active_addr[23:2], 2'b00};
            byte_value = memory_byte(base_addr + (nibble_index >> 1), active_flash);
            if ($test$plusargs("debug"))
                $display("response nibble %0d byte_addr=%h byte=%h ram[%0d]=%h",
                         nibble_index, base_addr + (nibble_index >> 1),
                         byte_value, base_addr[12:0] + (nibble_index >> 1),
                         ram_mem[base_addr[12:0] + (nibble_index >> 1)]);
            response_nibble = nibble_index[0] ? byte_value[3:0] : byte_value[7:4];
        end
    endfunction

    always @(negedge flash_cs_n or negedge ram_cs_n) begin
        if (flash_cs_n === ram_cs_n)
            $fatal(1, "Both or neither QSPI device selected");
        if (initialized && !flash_cs_n && !active_flash)
            $fatal(1, "Flash selected for a PSRAM transaction");
        if (initialized && !ram_cs_n && active_flash)
            $fatal(1, "PSRAM selected for a Flash transaction");
    end

    always @(posedge clk) begin
        if (rst_n && dut.state == 0 && valid && !ready) begin
            active_flash = flash;
            active_fetch = instruction_fetch;
            active_write = write_mask != 0;
            active_addr = addr;
            active_mask = write_mask;
            read_nibble_count = 0;
            write_nibble_count = 0;
            write_byte_count = 0;
            write_capture = 0;
        end
    end

    always @(negedge dut.sck) begin
        if (rst_n && dut.state == 4 && !active_write) begin
            dq_in = response_nibble(read_nibble_count);
            if ($test$plusargs("debug"))
                $display("read nibble %0d addr=%h value=%h left=%0d",
                         read_nibble_count, active_addr, dq_in, dut.left);
            read_nibble_count = read_nibble_count + 1'b1;
        end else
            dq_in = 4'b0;
    end

    always @(posedge clk) begin
        if (rst_n && dut.state == 4 && active_write && dut.spi_tick && !sck) begin
            write_capture = {write_capture[3:0], dq_out};
            if ($test$plusargs("debug"))
                $display("write nibble %0d value=%h capture=%h left=%0d mask=%b",
                         write_nibble_count, dq_out,
                         {write_capture[3:0], dq_out}, dut.left, active_mask);
            write_nibble_count = write_nibble_count + 1'b1;
            if (!write_nibble_count[0]) begin
                if ($test$plusargs("debug"))
                    $display("store write byte %h at offset %0d",
                             write_capture,
                             first_lane(active_mask) + write_byte_count);
                ram_mem[
                    (active_addr[12:0] & 13'h1ffc) +
                    first_lane(active_mask) +
                    write_byte_count
                ] = write_capture;
                write_byte_count = write_byte_count + 1'b1;
            end
        end
    end

    always @(posedge flash_cs_n or posedge ram_cs_n) begin
        if (rst_n && initialized) begin
            if (active_write &&
                write_nibble_count != expected_write_nibbles(active_mask))
                $fatal(1, "Write mask %b sent %0d nibbles, expected %0d",
                       active_mask, write_nibble_count,
                       expected_write_nibbles(active_mask));
        end
    end

    task automatic wait_initialized;
        begin
            while (!initialized) @(posedge clk);
            repeat (2) @(posedge clk);
            if (flash_cs_n !== 1'b1 || ram_cs_n !== 1'b1 || dq_oe !== 0)
                $fatal(1, "QSPI pins not idle after initialization");
        end
    endtask

    task automatic reset_dut;
        begin
            @(negedge clk);
            rst_n = 0;
            valid = 0;
            repeat (2) @(negedge clk);
            if (flash_cs_n !== 1'b1 || ram_cs_n !== 1'b1 ||
                sck !== 1'b0 || dq_oe !== 0)
                $fatal(1, "QSPI outputs were not safe in reset");
            rst_n = 1;
            wait_initialized();
        end
    endtask

    task automatic request_read(
        input use_flash,
        input fetch,
        input [23:0] read_addr,
        output [31:0] value
    );
        begin
            @(negedge clk);
            flash = use_flash;
            instruction_fetch = fetch;
            addr = read_addr;
            write_mask = 0;
            write_data = 0;
            valid = 1;
            while (!ready) @(posedge clk);
            value = read_data;
            @(negedge clk);
            valid = 0;
            instruction_fetch = 0;
            repeat (2) @(posedge clk);
        end
    endtask

    task automatic request_write(
        input [23:0] write_addr,
        input [31:0] shifted_data,
        input [3:0] mask
    );
        begin
            @(negedge clk);
            flash = 0;
            instruction_fetch = 0;
            addr = write_addr;
            write_mask = mask;
            write_data = shifted_data;
            valid = 1;
            while (!ready) @(posedge clk);
            @(negedge clk);
            valid = 0;
            write_mask = 0;
            repeat (2) @(posedge clk);
        end
    endtask

    function automatic [31:0] shift_for_mask(
        input [31:0] value,
        input [3:0] mask
    );
        begin
            shift_for_mask = value << (first_lane(mask) * 8);
        end
    endfunction

    integer i;
    integer random_address;
    integer source_lane;
    reg [31:0] random_value;
    reg [3:0] mask;
    reg [31:0] observed;
    reg [31:0] expected;
    reg [7:0] mask_offset;

    initial begin
        for (i = 0; i < 65536; i = i + 1)
            flash_mem[i] = (i * 8'h5d + (i >> 8) * 8'h31) & 8'hff;
        for (i = 0; i < 8192; i = i + 1)
            ram_mem[i] = (i * 8'h27 + (i >> 7) * 8'h93) & 8'hff;

        repeat (3) @(negedge clk);
        rst_n = 1;
        wait_initialized();

        // Exercise every byte, halfword, and word write mask the CPU can emit.
        for (i = 0; i < 7; i = i + 1) begin
            case (i)
                0: mask = 4'b0001;
                1: mask = 4'b0010;
                2: mask = 4'b0100;
                3: mask = 4'b1000;
                4: mask = 4'b0011;
                5: mask = 4'b1100;
                default: mask = 4'b1111;
            endcase
            random_address = 24'h001ff0 + i * 4;
            random_value = 32'h10203040 + i * 32'h11111111;
            request_write(
                random_address[23:0],
                shift_for_mask(random_value, mask),
                mask
            );
            request_read(0, 0, random_address[23:0], observed);
            source_lane = 0;
            for (integer lane = 0; lane < 4; lane = lane + 1) begin
                if (mask[lane]) begin
                    expected[lane * 8 +: 8] =
                        random_value[source_lane * 8 +: 8];
                    source_lane = source_lane + 1;
                end else
                    expected[lane * 8 +: 8] =
                        memory_byte(random_address[23:0] + lane, 0);
            end
            if (observed !== expected)
                $fatal(1, "Write mask %b failed: got %h expected %h",
                       mask, observed, expected);
        end

        // Repeated reads also exercise the direct-mapped instruction-line cache.
        for (i = 0; i < 32; i = i + 1) begin
            request_read(1, 1, 24'h00fff8 - i * 8, observed);
            expected = {
                memory_byte(24'h00fff8 - i * 8 + 3, 1),
                memory_byte(24'h00fff8 - i * 8 + 2, 1),
                memory_byte(24'h00fff8 - i * 8 + 1, 1),
                memory_byte(24'h00fff8 - i * 8 + 0, 1)
            };
            if (observed !== expected)
                $fatal(1, "Flash boundary/cache read failed at %h", 24'h00fff8 - i * 8);
            request_read(1, 1, 24'h00fff8 - i * 8, observed);
            if (observed !== expected)
                $fatal(1, "Cached Flash read changed data at %h", 24'h00fff8 - i * 8);
        end

        // PSRAM first and last words must remain independent of the 23-bit wrap.
        request_write(24'h000000, 32'h89abcdef, 4'b1111);
        request_write(24'h7ffffc, 32'h76543210, 4'b1111);
        request_read(0, 0, 24'h000000, observed);
        if (observed !== 32'h89abcdef)
            $fatal(1, "PSRAM low boundary failed");
        request_read(0, 0, 24'h7ffffc, observed);
        if (observed !== 32'h76543210)
            $fatal(1, "PSRAM high boundary failed");

        // Random word read/modify/write traffic around both PSRAM boundaries.
        for (i = 0; i < 256; i = i + 1) begin
            case (i % 4)
                0: random_address = 24'h000000 + i * 4;
                1: random_address = 24'h001000 - i * 4;
                2: random_address = 24'h7ff000 + i * 4;
                default: random_address = 24'h7ffffc - i * 4;
            endcase
            random_value = $random;
            request_write(random_address[23:0], random_value, 4'b1111);
            request_read(0, 0, random_address[23:0], observed);
            if (observed !== random_value)
                $fatal(1, "Random PSRAM transaction failed at %h", random_address);
        end

        // Mixed-width traffic over the full PSRAM address range.
        for (i = 0; i < 1024; i = i + 1) begin
            random_address = $urandom_range(0, 24'h7ffffc) & 24'hfffffc;
            case ($urandom_range(0, 6))
                0: mask = 4'b0001;
                1: mask = 4'b0010;
                2: mask = 4'b0100;
                3: mask = 4'b1000;
                4: mask = 4'b0011;
                5: mask = 4'b1100;
                default: mask = 4'b1111;
            endcase
            random_value = $urandom;
            request_write(
                random_address[23:0],
                shift_for_mask(random_value, mask),
                mask
            );
            request_read(0, 0, random_address[23:0], observed);
            source_lane = 0;
            for (integer lane = 0; lane < 4; lane = lane + 1) begin
                if (mask[lane]) begin
                    expected[lane * 8 +: 8] =
                        random_value[source_lane * 8 +: 8];
                    source_lane = source_lane + 1;
                end else
                    expected[lane * 8 +: 8] =
                        memory_byte(random_address[23:0] + lane, 0);
            end
            if (observed !== expected)
                $fatal(1, "Mixed PSRAM access failed at %h mask=%b",
                       random_address, mask);
        end

        // Abort transactions in CMD, ADDRESS, DUMMY, and DATA and ensure recovery.
        for (i = 0; i < 4; i = i + 1) begin
            random_address = 24'h002000 + i * 16;
            @(negedge clk);
            valid = 1;
            flash = 1;
            instruction_fetch = 1;
            addr = random_address[23:0];
            wait (dut.state == (i == 3 ? 4 : i + 1));
            repeat (i + 1) @(negedge clk);
            rst_n = 0;
            valid = 0;
            repeat (3) @(negedge clk);
            rst_n = 1;
            wait_initialized();
            request_read(1, 1, random_address[23:0], observed);
            expected = {
                memory_byte(random_address[23:0] + 3, 1),
                memory_byte(random_address[23:0] + 2, 1),
                memory_byte(random_address[23:0] + 1, 1),
                memory_byte(random_address[23:0] + 0, 1)
            };
            if (observed !== expected)
                $fatal(1, "Read after reset during QSPI state %0d failed", i + 1);
        end

        $display("QSPI boundary, cache, mask, and reset stress PASS");
        $finish;
    end

    initial begin
        #20_000_000;
        $fatal(1, "QSPI stress simulation timed out");
    end
endmodule

`default_nettype wire
