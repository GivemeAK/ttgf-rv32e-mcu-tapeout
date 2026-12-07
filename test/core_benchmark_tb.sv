`timescale 1ns/1ps
`default_nettype none

module core_benchmark_tb;
    localparam integer INSTRUCTIONS = 5003;

    reg clk = 0;
    always #5 clk = !clk;
    reg rst_n = 0;
    wire valid, instruction_fetch, halted;
    wire [31:0] addr, write_data;
    wire [3:0] write_mask;
    wire [2:0] fault;
    reg [31:0] program_mem [0:31];
    wire ready = valid;
    wire error = 0;
    wire [31:0] read_data = program_mem[addr[6:2]];
    integer cycles = 0;

    rv32e_core dut (
        .clk(clk),
        .rst_n(rst_n),
        .timer_irq(1'b0),
        .uart_irq(1'b0),
        .debug_halt_request(1'b0),
        .valid(valid),
        .instruction_fetch(instruction_fetch),
        .addr(addr),
        .write_data(write_data),
        .write_mask(write_mask),
        .ready(ready),
        .error(error),
        .read_data(read_data),
        .halted(halted),
        .fault(fault)
    );

    always @(posedge clk)
        if (rst_n && !halted)
            cycles = cycles + 1;

    initial begin
        for (integer i = 0; i < 32; i = i + 1)
            program_mem[i] = 32'h00000013;
        program_mem[0] = 32'h3e800613; // addi x12, x0, 1000
        program_mem[1] = 32'h00000693; // addi x13, x0, 0
        program_mem[2] = 32'h00368693; // addi x13, x13, 3
        program_mem[3] = 32'h0556c713; // xori x14, x13, 0x55
        program_mem[4] = 32'h00371713; // slli x14, x14, 3
        program_mem[5] = 32'hfff60613; // addi x12, x12, -1
        program_mem[6] = 32'hfe0618e3; // bne x12, x0, -16
        program_mem[7] = 32'h00100073; // ebreak

        repeat (3) @(negedge clk);
        rst_n = 1;
        wait (halted);
        #1;
        if (fault != 3'd5)
            $fatal(1, "Benchmark ended with fault %0d", fault);
        if (cycles > 16000)
            $fatal(1, "Core benchmark regressed to %0d cycles", cycles);

        $display(
            "Core benchmark PASS: %0d instructions in %0d cycles, %.3f IPC",
            INSTRUCTIONS,
            cycles,
            INSTRUCTIONS * 1.0 / cycles
        );
        $finish;
    end

    initial begin
        #1000000;
        $fatal(1, "Core benchmark timed out");
    end
endmodule

`default_nettype wire
