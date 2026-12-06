.section .text.vectors, "ax", @progbits
    j _start
    .org 0x10
    j freertos_risc_v_trap_handler

.section .text.start, "ax", @progbits
.globl _start
_start:
    la sp, __stack_top
    la t0, __data_load
    la t1, __data_start
    la t2, __data_end
1:
    beq t1, t2, 2f
    lw a0, 0(t0)
    sw a0, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    j 1b
2:
    la t0, __bss_start
    la t1, __bss_end
3:
    beq t0, t1, 4f
    sw zero, 0(t0)
    addi t0, t0, 4
    j 3b
4:
    call main
    ebreak
5:
    j 5b
