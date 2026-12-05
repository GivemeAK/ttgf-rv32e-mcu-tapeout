## How it works

The multicycle RV32E core starts at address zero and accesses a 64 KiB
external SPI RAM for instructions, stack and data. Memory-mapped registers
provide UART TX, eight GPIO inputs and eight GPIO outputs. The read-only
cycle counter is at `0x10000020`; the read-only SPI transaction counter is at
`0x10000024` and increments on each assertion of chip select, including each
byte write transaction. Both counters are 32-bit and wrap.

Instruction fetch uses four direct-mapped 8-byte cache lines. A miss reads
two aligned words in one SRAM transaction. Data reads bypass the cache.
A CPU store to a cached line invalidates that line before writing to SRAM.
The system clock target is 4 MHz. UART TX uses 115200 baud, 8N1.

## How to test

Hold reset low while the external host configures the SRAM for sequential
access and loads the SDK self-test binary starting at address zero. Release
the host's SPI output drivers before releasing reset. Clock the ASIC at
4 MHz and monitor UART_TX for the self-test result. HALTED asserts when
execution stops. FAULT asserts for any nonzero stop reason, including the
self-test firmware's terminating EBREAK.

For simulation, run `make test alu-test`. Run `make fetch-buffer-test`
to test the SPI counter and an instruction overwritten in the external SRAM
after it has been cached.

## External hardware

A 23LC512-compatible SPI RAM, a pull-up on its chip select, a host that can
load the RAM while holding ASIC reset low, and a UART receiver or logic analyzer.
