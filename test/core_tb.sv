`timescale 1ns/1ps
`default_nettype none

module core_tb;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst_n = 0;
    wire valid, halted;
    wire [31:0] addr, write_data;
    wire [31:0] debug_pc, debug_instruction, debug_memory_address;
    wire [3:0] write_mask;
    wire [2:0] fault, debug_state;
    wire debug_halt_request = 1'b0;
    reg [31:0] ram [0:127];
    reg [1:0] delay_count = 0;
    wire ready = valid && delay_count == 3;
    wire error = addr >= 512;
    wire [31:0] read_data = ram[addr[8:2]];
    rv32e_core dut (.instruction_fetch(), .timer_irq(1'b0), .uart_irq(1'b0), .*);

    reg waiting = 0;
    reg [31:0] saved_addr, saved_data;
    reg [3:0] saved_mask;
    integer lane;
    always @(posedge clk) begin
        if (!rst_n || !valid || ready) delay_count <= 0;
        else delay_count <= delay_count + 1'b1;
        if (rst_n && waiting) begin
            if (!valid || {addr, write_mask} !== {saved_addr, saved_mask})
                $fatal(1, "Request changed while waiting");
            if (write_mask != 0 && write_data !== saved_data)
                $fatal(1, "Write data changed while waiting");
        end
        waiting <= rst_n && valid && !ready;
        saved_addr <= addr;
        saved_mask <= write_mask;
        saved_data <= write_data;
        if (ready && !error)
            for (lane = 0; lane < 4; lane = lane + 1)
                if (write_mask[lane]) ram[addr[8:2]][lane*8 +: 8] <= write_data[lane*8 +: 8];
    end

    task reset_core;
        begin
            @(negedge clk);
            rst_n = 0;
            repeat (2) @(negedge clk);
            rst_n = 1;
        end
    endtask

    task expect_fault(input [2:0] expected);
        begin
            wait (halted);
            #1;
            if (fault !== expected || valid) $fatal(1, "Expected fault %d; got %d", expected, fault);
        end
    endtask

    initial begin
        ram[0]  = 32'h10000093; // addi x1, x0, 256
        ram[1]  = 32'hfff00113; // addi x2, x0, -1
        ram[2]  = 32'h002080a3; // sb x2, 1(x1)
        ram[3]  = 32'h00108183; // lb x3, 1(x1)
        ram[4]  = 32'h0010c203; // lbu x4, 1(x1)
        ram[5]  = 32'h00218463; // beq x3, x2, +8
        ram[6]  = 32'h00000073; // ecall indicates test failure
        ram[7]  = 32'h402202b3; // sub x5, x4, x2
        ram[8]  = 32'h00509123; // sh x5, 2(x1)
        ram[9]  = 32'h0020d303; // lhu x6, 2(x1)
        ram[10] = 32'h008003ef; // jal x7, +8
        ram[11] = 32'h00000073;
        ram[12] = 32'h00708823; // sb x7, 16(x1)
        ram[13] = 32'h0060aa23; // sw x6, 20(x1)
        ram[14] = 32'h00100073; // ebreak
        ram[64] = 32'h12345678;
        reset_core();
        expect_fault(5);
        if (ram[64] !== 32'h0100ff78 || ram[68][7:0] !== 44 || ram[69] !== 256)
            $fatal(1, "Incorrect memory signature: %h %h %h", ram[64], ram[68], ram[69]);

        ram[0] = 32'h00100813; // addi x16, x0, 1: reserved on RV32E
        reset_core();
        expect_fault(1);
        ram[0] = 32'h00202083; // lw x1, 2(x0): misaligned
        reset_core();
        expect_fault(2);
        ram[0] = 32'h20002083; // lw x1, 512(x0): bus error
        reset_core();
        expect_fault(3);
        $display("RV32E core smoke test PASS");
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "Simulation timed out");
    end
endmodule
