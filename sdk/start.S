.section .text.start, "ax", @progbits
.globl _start

.macro UART_CHAR value
    li t0, 0x10000000
.Luart_wait_\@:
    lw t1, 4(t0)
    andi t1, t1, 1
    beqz t1, .Luart_wait_\@
    li t1, \value
    sb t1, 0(t0)
.endm

_start:
#ifdef EARLY_POST
    UART_CHAR 'F'
#endif

    // Validate PSRAM before any C code can place a return address on the stack.
    li t0, 0x01000000
    li t1, 0x5aa5c33c
    sw t1, 0(t0)
    lw t2, 0(t0)
    bne t1, t2, .Lpsram_fail
#ifdef EARLY_POST
    UART_CHAR 'R'
#endif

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
#ifdef EARLY_POST
    UART_CHAR 'D'
#endif
    la t0, __bss_start
    la t1, __bss_end
3:
    beq t0, t1, 4f
    sw zero, 0(t0)
    addi t0, t0, 4
    j 3b
4:
#ifdef EARLY_POST
    UART_CHAR 'B'

    addi t0, sp, -4
    li t1, 0xc001d00d
    sw t1, 0(t0)
    lw t2, 0(t0)
    bne t1, t2, .Lpost_fail
    UART_CHAR 'S'
#endif
    call main
    ebreak
5:
    j 5b

#ifdef EARLY_POST
.Lpost_fail:
    UART_CHAR '!'
    ebreak
#endif

.section .text.bootfault, "ax", @progbits
.Lpsram_fail:
    UART_CHAR 'P'
    UART_CHAR 'S'
    UART_CHAR 'R'
    UART_CHAR 'A'
    UART_CHAR 'M'
    UART_CHAR ' '
    UART_CHAR 'F'
    UART_CHAR 'A'
    UART_CHAR 'I'
    UART_CHAR 'L'
    UART_CHAR 10
    ebreak
