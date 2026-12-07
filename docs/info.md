## How it works

Rivulet targets the Tiny Tapeout QSPI Pmod. The multicycle RV32E core
executes directly from the W25Q128JV Flash. The first APS6404L PSRAM provides
stack and writable data. The second PSRAM remains deselected. A two-entry
instruction cache holds two adjacent 8-byte lines, covering up to 16 bytes of
aligned Flash code without re-fetching either line. Flash data loads bypass it. The PSRAM controller
merges consecutive enabled bytes within each CPU write into one transaction.

UART RX is on `ui[3]` and TX is on `uo[4]`, both at 115200 baud (8N1).
The SDK can use the following additional registers:

| Address | Operation |
|---|---|
| `0x10000008` | Read and consume the oldest UART RX byte. Poll status before reading. |
| `0x1000000c` | UART status: bit 0 available, bit 1 overrun. Write bit 1 as a word to clear overrun. |
| `0x10000020` | Read the free-running 32-bit cycle counter. At 8 MHz, 8000 cycles equal 1 ms. |
| `0x10000028` | Write any word to acknowledge the pending periodic machine-timer interrupt. |
| `0x1000002c` | One-shot timer compare value. The upper 16 bits are ignored. |
| `0x10000030` | Timer status. Read bit 0 for armed and bit 1 for pending. Write bit 0 to arm or clear it to disarm. |
| `0x10000040` | MCU status: bit 0 halted, bits 3:1 fault reason. |
| `0x10000044` | PC captured at the most recent hard fault or EBREAK. |

The reset default retains the 65,536-cycle periodic tick used by the
existing FreeRTOS port. To schedule a programmable one-shot event, write
the desired low 16 bits of the cycle counter to `0x1000002c`, then write
`1` to `0x10000030`. A match sets pending, raises the timer interrupt, and
automatically clears armed. Acknowledge pending through `0x10000028`.
Intervals longer than 65,535 cycles can be formed by chaining events.
The last HALT PC is latched for post-mortem reporting over the UART.

Run `make peripheral-test` for the UART FIFO and cycle counter regression.

The core exposes a compact machine-mode trap interface:

| CSR | Supported behavior |
|---|---|
| `mstatus` | Global interrupt enable in bit 3 and previous enable in bit 7 |
| `mie` | Timer interrupt in bit 7 and UART interrupt in bit 11 |
| `mtvec` | Fixed trap vector at `0x10` |
| `mepc` | Saved return PC |
| `mcause` | `0x80000007` timer, `0x8000000b` UART, or 11 for `ecall` |
| `mip` | Pending timer and UART interrupt bits |

The test ROM uses timer interrupts and `ecall` to switch between two stacks
and task PCs. Run `make irq-test` to exercise timer delivery, UART interrupt
delivery, context switching, and `mret`.

At an 8 MHz project clock the controller supplies 4 MHz SCK. Flash reads use
EBh (1-4-4) with mode byte FFh and four dummy clocks. PSRAM uses EBh and 38h (1-4-4), retaining
SPI command mode. A startup delay of 256 us precedes PSRAM reset-enable
and reset (66h, 99h). Flash must have QE enabled as on the official Pmod.
The SDK copies initialized data from Flash to PSRAM and clears BSS at boot.

## How to test

Compile with `make build/selftest.hex`, producing `build/selftest.bin`.
Program and verify this binary at offset zero of the Pmod Flash using the
Tiny Tapeout QSPI flashing guide. Release the programming host's BIDIR
drivers before enabling the project. Set the project clock to 8 MHz and
reset the ASIC. At the next power cycle the Flash image is retained.

Monitor `uo[4]` at 115200 baud, 8N1 for `RV32E SELFTEST PASS`.
The firmware finishes with EBREAK, raising HALTED on `uo[5]` and the
nonzero stop-reason flag on `uo[6]`.
Use `make test alu-test` to run the functional simulations.

## External hardware

Tiny Tapeout QSPI Pmod, connected to BIDIR. Connect a 3.3 V logic UART
receiver to `uo[4]`, or use the supported onboard UART bridge.
