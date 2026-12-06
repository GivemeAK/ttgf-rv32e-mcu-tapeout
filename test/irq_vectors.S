.section .text.vectors,"ax",@progbits
    j _start
    .org 0x10
    j trap_entry

.text
.balign 4
trap_entry:
    # psABI-aligned frame: return PC, mstatus, then every writable GPR except sp.
    addi sp, sp, -64
    sw ra, 8(sp)
    sw gp, 12(sp)
    sw tp, 16(sp)
    sw t0, 20(sp)
    sw t1, 24(sp)
    sw t2, 28(sp)
    sw s0, 32(sp)
    sw s1, 36(sp)
    sw a0, 40(sp)
    sw a1, 44(sp)
    sw a2, 48(sp)
    sw a3, 52(sp)
    sw a4, 56(sp)
    sw a5, 60(sp)
    csrr t0, mepc
    sw t0, 0(sp)
    csrr t0, mstatus
    sw t0, 4(sp)
    mv a0, sp
    csrr a1, mcause
    call irq_dispatch
    mv sp, a0
    lw t0, 0(sp)
    csrw mepc, t0
    lw t0, 4(sp)
    csrw mstatus, t0
    lw ra, 8(sp)
    lw gp, 12(sp)
    lw tp, 16(sp)
    lw t0, 20(sp)
    lw t1, 24(sp)
    lw t2, 28(sp)
    lw s0, 32(sp)
    lw s1, 36(sp)
    lw a0, 40(sp)
    lw a1, 44(sp)
    lw a2, 48(sp)
    lw a3, 52(sp)
    lw a4, 56(sp)
    lw a5, 60(sp)
    addi sp, sp, 64
    mret
