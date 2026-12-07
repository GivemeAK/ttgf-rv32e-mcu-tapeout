`timescale 1ns/1ps
`default_nettype none

module csr_immediate_tb;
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

    initial begin
        for (integer i = 0; i < 32; i = i + 1)
            program_mem[i] = 32'h00000013;
        program_mem[0] = 32'h300450f3; // csrrwi x1, mstatus, 8
        program_mem[1] = 32'h30046173; // csrrsi x2, mstatus, 8
        program_mem[2] = 32'h300471f3; // csrrci x3, mstatus, 8
        program_mem[3] = 32'h30007273; // csrrci x4, mstatus, 0
        program_mem[4] = 32'h300462f3; // csrrsi x5, mstatus, 8
        program_mem[5] = 32'h00100073; // ebreak

        repeat (3) @(negedge clk);
        rst_n = 1;
        wait (halted);
        #1;

        if (fault != 3'd5)
            $fatal(1, "CSR immediate test ended with fault %0d", fault);
        if (dut.registers[1] !== 32'h00001800 ||
            dut.registers[2] !== 32'h00001808 ||
            dut.registers[3] !== 32'h00001808 ||
            dut.registers[4] !== 32'h00001800 ||
            dut.registers[5] !== 32'h00001800)
            $fatal(
                1,
                "CSR immediate values x1=%h x2=%h x3=%h x4=%h x5=%h",
                dut.registers[1],
                dut.registers[2],
                dut.registers[3],
                dut.registers[4],
                dut.registers[5]
            );

        $display("CSR immediate register/set/clear semantics PASS");
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "CSR immediate simulation timed out");
    end
endmodule

`default_nettype wire
