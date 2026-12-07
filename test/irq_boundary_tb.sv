`timescale 1ns/1ps
`default_nettype none

module irq_boundary_tb;
    reg clk = 0;
    always #5 clk = !clk;

    reg rst_n = 0;
    reg timer_irq = 0;
    reg uart_irq = 0;
    wire valid;
    wire instruction_fetch;
    wire [31:0] addr;
    wire [31:0] write_data;
    wire [3:0] write_mask;
    wire halted;
    wire [2:0] fault;
    wire ready = valid;
    wire error = 0;

    reg [31:0] program_mem [0:63];
    wire [31:0] read_data = program_mem[addr[7:2]];
    rv32e_core dut (
        .clk(clk),
        .rst_n(rst_n),
        .timer_irq(timer_irq),
        .uart_irq(uart_irq),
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

    task automatic reset_core;
        begin
            @(negedge clk);
            rst_n = 0;
            timer_irq = 0;
            uart_irq = 0;
            repeat (3) @(negedge clk);
            rst_n = 1;
        end
    endtask

    task automatic wait_irq_armed;
        begin
            wait (dut.vector_armed && dut.global_ie && dut.timer_ie);
            repeat (2) @(posedge clk);
        end
    endtask

    task automatic run_phase(input integer phase);
        integer cycles;
        begin
            reset_core();
            wait_irq_armed();

            @(negedge clk);
            timer_irq = 1;
            wait (dut.state == 3'd0 && dut.pc == 32'h10);
            @(negedge clk);
            timer_irq = 0;

            for (cycles = 0; cycles < phase; cycles = cycles + 1)
                @(negedge clk);
            timer_irq = 1;

            cycles = 0;
            while (dut.registers[3] != 32'd2 && cycles < 200) begin
                @(posedge clk);
                cycles = cycles + 1;
            end
            timer_irq = 0;

            if (dut.registers[3] != 32'd2)
                $fatal(1, "IRQ pending near mret phase %0d was lost; handled=%h",
                       phase, dut.registers[3]);
            if (dut.return_pc < 32'h20 || dut.return_pc[1:0] != 0)
                $fatal(1, "Invalid return PC %h for phase %0d",
                       dut.return_pc, phase);

            repeat (20) @(posedge clk);
            if (dut.pc < 32'h20 || halted || fault != 0)
                $fatal(1, "Core did not resume after mret phase %0d", phase);
        end
    endtask

    initial begin
        for (integer i = 0; i < 64; i = i + 1)
            program_mem[i] = 32'h00000013; // nop

        program_mem[0] = 32'h0200006f; // jump over the trap vector into main
        program_mem[4] = 32'h00118193; // trap: addi x3, x3, 1
        program_mem[5] = 32'h30200073; // mret
        program_mem[8] = 32'h01000093; // addi x1, x0, 16
        program_mem[9] = 32'h30509073; // csrw mtvec, x1
        program_mem[10] = 32'h08000093;// addi x1, x0, 0x80
        program_mem[11] = 32'h30409073;// csrw mie, x1
        program_mem[12] = 32'h00000193;// addi x3, x0, 0
        program_mem[13] = 32'h00800093;// addi x1, x0, 8
        program_mem[14] = 32'h3000a073;// csrs mstatus, x1
        program_mem[15] = 32'h00110113;// main loop addi x2, x2, 1
        program_mem[16] = 32'h0000006f;// jal x0, 0

        for (integer phase = 0; phase < 14; phase = phase + 1)
            run_phase(phase);

        $display("Interrupt pending around mret boundary PASS (14 phases)");
        $finish;
    end

    initial begin
        #100_000;
        $fatal(1, "Interrupt boundary simulation timed out");
    end
endmodule

`default_nettype wire
