`timescale 1ns/1ps
`default_nettype none

module random_core_tb;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst_n = 0;
    wire valid, instruction_fetch, halted;
    wire [31:0] addr, write_data;
    wire [31:0] debug_pc, debug_instruction, debug_memory_address;
    wire [3:0] write_mask;
    wire [2:0] fault, debug_state;
    wire debug_halt_request = 1'b0;
    reg [31:0] memory [0:16383];
    reg [31:0] expected_registers [0:15];
    reg [31:0] expected_data [0:511];
    reg [31:0] expected_trace [0:16383];
    string directory, filename;
    integer lane;
    integer trace_count_file;
    integer trace_count;
    integer completed_instructions = 0;
    reg [2:0] previous_state = 3'd4;
    reg retire_check_pending = 0;
    reg [31:0] retire_check_index;

    wire ready = valid;
    wire error = addr >= 32'h10000;
    wire [31:0] read_data = memory[addr[15:2]];
    rv32e_core dut (
        .instruction_fetch(),
        .timer_irq(1'b0),
        .uart_irq(1'b0),
        .*
    );

    always @(posedge clk) begin
        if (ready && !error && write_mask != 0)
            for (lane = 0; lane < 4; lane = lane + 1)
                if (write_mask[lane])
                    memory[addr[15:2]][lane*8 +: 8] <= write_data[lane*8 +: 8];
        if (rst_n) begin
            if ((previous_state == 3'd1 || previous_state == 3'd2 ||
                 previous_state == 3'd3) && dut.state == 3'd0) begin
                if (completed_instructions >= trace_count)
                    $fatal(1, "Retired more instructions than expected");
                retire_check_pending <= 1;
                retire_check_index <= completed_instructions;
                completed_instructions <= completed_instructions + 1;
            end
            previous_state <= dut.state;
        end
    end

    // The core stages register writeback for one cycle while the next
    // instruction fetch is in progress. Sample each retired instruction at
    // the following falling edge, after that writeback has committed.
    always @(negedge clk) begin
        if (rst_n && retire_check_pending) begin
            if (retire_check_index >= 15)
                for (lane = 0; lane < 16; lane = lane + 1)
                    if (dut.registers[lane] !==
                        expected_trace[retire_check_index * 16 + lane])
                        $fatal(
                            1,
                            "Instruction %0d register x%0d mismatch: got %h expected %h",
                            retire_check_index,
                            lane,
                            dut.registers[lane],
                            expected_trace[retire_check_index * 16 + lane]
                        );
            retire_check_pending <= 0;
        end
    end

    initial begin
        if (!$value$plusargs("dir=%s", directory))
            $fatal(1, "Missing random-test directory");
        for (integer i = 0; i < 16384; i = i + 1)
            memory[i] = 32'b0;
        $sformat(filename, "%s/program.hex", directory);
        $readmemh(filename, memory);
        $sformat(filename, "%s/initial_data.hex", directory);
        $readmemh(filename, memory, 2048, 2559);
        $sformat(filename, "%s/expected_regs.hex", directory);
        $readmemh(filename, expected_registers);
        $sformat(filename, "%s/expected_data.hex", directory);
        $readmemh(filename, expected_data);
        $sformat(filename, "%s/expected_trace.hex", directory);
        $readmemh(filename, expected_trace);
        $sformat(filename, "%s/trace_count.txt", directory);
        trace_count_file = $fopen(filename, "r");
        if (trace_count_file == 0)
            $fatal(1, "Unable to open trace count");
        if ($fscanf(trace_count_file, "%d", trace_count) != 1)
            $fatal(1, "Unable to read trace count");
        $fclose(trace_count_file);

        repeat (2) @(negedge clk);
        rst_n = 1;
        wait (halted);
        @(negedge clk);

        if (completed_instructions != trace_count)
            $fatal(
                1,
                "Retired %0d instructions; expected %0d",
                completed_instructions,
                trace_count
            );
        for (integer i = 0; i < 16; i = i + 1)
            if (dut.registers[i] !== expected_registers[i])
                $fatal(
                    1,
                    "Register x%0d mismatch: got %h expected %h",
                    i,
                    dut.registers[i],
                    expected_registers[i]
                );
        for (integer i = 0; i < 512; i = i + 1)
            if (memory[2048 + i] !== expected_data[i])
                $fatal(
                    1,
                    "Data word %0d mismatch: got %h expected %h",
                    i,
                    memory[2048 + i],
                    expected_data[i]
                );
        if (fault !== 3'd5)
            $fatal(1, "Expected EBREAK fault, got %0d", fault);
        $display("RV32E random differential PASS: %s", directory);
        $finish;
    end

    initial begin
        wait (rst_n);
        #1000000;
        $fatal(1, "Random differential simulation timed out");
    end
endmodule

`default_nettype wire
