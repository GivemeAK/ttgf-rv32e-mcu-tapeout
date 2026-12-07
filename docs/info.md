## How it works

Rivulet targets the Tiny Tapeout QSPI Pmod. The multicycle RV32E core
executes directly from the W25Q128JV Flash. The first APS6404L PSRAM provides
stack and writable data. The second PSRAM remains deselected. A two-entry
instruction cache holds two adjacent 8-byte lines, covering up to 16 bytes of
aligned Flash code without re-fetching either line. Flash data loads bypass it. The PSRAM controller
merges consecutive enabled bytes within each CPU write into one transaction.

UART RX is on `ui[3]` and TX is on `uo[4]`, both at 115200 baud (8N1).
For normal firmware operation, keep `ui[0]` and `ui[7]` low.
The SDK can use the following additional registers:

| Address | Operation |
|---|---|
| `0x10000008` | Read and consume the oldest UART RX byte. Poll status before reading. |
| `0x1000000c` | UART status: bit 0 available, bit 1 overrun. Write bit 1 as a word to clear overrun. |
| `0x10000020` | Read the free-running 32-bit cycle counter. At 8 MHz, 8000 cycles equal 1 ms. |
| `0x10000028` | Write any word to acknowledge the pending periodic machine-timer interrupt. |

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

## Debug access

The design provides two pin-controlled debug mechanisms without JTAG.

`ui[0]` is `HALT_REQUEST`. After two synchronization clocks, holding it high
pauses the core at the next `DECODE` boundary, after the current memory
transaction has completed. `PC`, instruction and memory address remain stable.
Releasing `ui[0]` resumes from the same `PC`.

`ui[7]` selects `DEBUG_VIEW`. While it is high, `uo[7:0]` no longer carries the
normal GPIO, UART and status pins. `ui[6:4]` instead selects one debug byte:

| `ui[6:4]` | `uo[7:0]` |
|---|---|
| 0 | `PC[7:0]` |
| 1 | `PC[15:8]` |
| 2 | `PC[23:16]` |
| 3 | `instruction[7:0]` |
| 4 | `instruction[15:8]` |
| 5 | `memory_address[7:0]` |
| 6 | `memory_address[15:8]` |
| 7 | `{halted, fault_nonzero, fault[2:0], core_state[2:0]}` |

The debug view changes only the pin output mux. It does not stop or otherwise
alter CPU execution.

Fatal synchronous faults enter HALT and trigger a one-shot 16-byte UART packet
after any preceding application UART byte has completed:

| Byte | Value |
|---|---|
| 0 | `A5` |
| 1 | `5A` |
| 2 | packet version `01` |
| 3 | fault code |
| 4-6 | `PC[23:0]`, little endian |
| 7-10 | instruction, little endian |
| 11-13 | last memory address, little endian |
| 14 | core state, HALT is 4 |
| 15 | XOR of bytes 0-14 |

Intentional BREAKPOINT termination, fault code 5, does not emit the binary
packet. The packet logic directly observes the state already held in the core.
It does not add a second PC or instruction capture register.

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
