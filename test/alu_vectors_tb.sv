`timescale 1ns/1ps
`default_nettype none

module alu_vectors_tb;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst_n = 0;
    wire valid, halted;
    wire [31:0] addr, write_data;
    wire [31:0] debug_pc, debug_instruction, debug_memory_address;
    wire [3:0] write_mask;
    wire [2:0] fault, debug_state;
    wire debug_halt_request = 1'b0;
    wire ready = valid;
    wire error = 0;
    reg [31:0] program_words [0:3074];
    reg [31:0] expected [0:1279];
    wire [31:0] read_data = addr < 12300 ? program_words[addr[13:2]] : 32'b0;
    rv32e_core dut (.instruction_fetch(), .timer_irq(1'b0), .uart_irq(1'b0), .*);

    integer seen = 0;
    always @(posedge clk) if (valid && write_mask != 0) begin
        if (seen >= 1280 || addr !== 32'h10000000 || write_mask !== 4'hf ||
            write_data !== expected[seen])
            $fatal(1, "ALU vector %0d: got %h expected %h", seen, write_data, expected[seen]);
        seen <= seen + 1;
    end

    string vectors;
    initial begin
        if (!$value$plusargs("vectors=%s", vectors)) $fatal(1, "Missing vector directory");
        $readmemh({vectors, "/alu-program.hex"}, program_words);
        $readmemh({vectors, "/alu-expected.hex"}, expected);
        repeat (3) @(negedge clk);
        rst_n = 1;
        wait (halted);
        if (seen != 1280 || fault !== 5) $fatal(1, "Premature halt after %0d vectors", seen);
        $display("PASS: %0d signed, unsigned, shift and logic ALU vectors", seen);
        $finish;
    end
    initial begin
        #200000;
        $fatal(1, "ALU vector test timed out");
    end
endmodule
