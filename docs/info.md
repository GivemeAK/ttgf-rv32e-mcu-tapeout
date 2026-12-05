## How it works

This revision targets the Tiny Tapeout QSPI Pmod. The multicycle RV32E
executes directly from the W25Q128JV Flash. The first APS6404L PSRAM provides
stack and writable data. The second PSRAM remains deselected. A 32-byte instruction cache holds two
aligned 16-byte Flash lines. Flash data loads bypass it. The PSRAM controller
merges consecutive enabled bytes within each CPU write into one transaction.

UART RX is on `ui[3]` and TX is on `uo[4]`, both at 115200 baud (8N1).
The SDK can use the following additional registers:

| Address | Operation |
|---|---|
| `0x10000008` | Read and consume the oldest UART RX byte. Poll status before reading. |
| `0x1000000c` | UART status: bit 0 available, bit 1 overrun. Write bit 1 as a word to clear overrun. |
| `0x10000028` | Timer deadline. A word write arms the one-shot comparator and clears prior pending state. |
| `0x1000002c` | Timer status: bit 0 pending, bit 1 armed. Write bit 0 as a word to acknowledge. |

The timer compares against the existing 32-bit cycle counter. Schedule a
deadline far enough ahead to allow the register write to complete. At 8 MHz,
1 ms is 8000 ticks. Software polls the sticky pending bit.
Run `make peripheral-test` for the UART FIFO and timer firmware regression.

At an 8 MHz project clock the controller supplies 4 MHz SCK. Flash reads use
6Bh (1-1-4) with eight dummy clocks. PSRAM uses EBh and 38h (1-4-4), retaining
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
