## How it works

The multicycle RV32E core starts at address zero and accesses a 64 KiB
external SPI RAM for instructions, stack and data. Memory-mapped registers
provide UART TX, eight GPIO inputs, eight GPIO outputs and a cycle counter.
The system clock target is 4 MHz. UART TX uses 115200 baud, 8N1.

## How to test

Hold reset low while the external host configures the SRAM for sequential
access and loads the SDK self-test binary starting at address zero. Release
the host's SPI output drivers before releasing reset. Clock the ASIC at
4 MHz and monitor UART_TX for the self-test result. HALTED asserts when
execution stops. FAULT asserts for any nonzero stop reason, including the
self-test firmware's terminating EBREAK.

## External hardware

A 23LC512-compatible SPI RAM, a pull-up on its chip select, a host that can
load the RAM while holding ASIC reset low, and a UART receiver or logic analyzer.
