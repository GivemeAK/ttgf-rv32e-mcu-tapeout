# Rivulet: A QSPI-Native RV32E MCU

The 8 MHz Rivulet RV32E MCU boots from W25Q128JV Flash on the official Tiny Tapeout QSPI
Pmod. A two-entry instruction cache keeps adjacent 8-byte Flash lines resident
while executing short loops. The first APS6404L is used as PSRAM. Firmware
survives power-off in Flash. The SDK reconstructs its writable data in PSRAM
after every reset.

| Address | Function |
|---|---|
| 0x00000000-0x00FFFFFF | 16 MiB Flash, read only, reset vector at zero |
| 0x01000000-0x017FFFFF | 8 MiB PSRAM A |
| 0x10000000 / 0x10000004 | UART TX byte / ready |
| 0x10000010 / 0x10000014 | GPIO output / input |
| 0x10000020 / 0x10000024 | Cycle count / memory transactions |

GPIO outputs use bits 0-3 and 7. Output pins 4-6 are UART TX, HALTED,
and FAULT. FAULT also asserts on the self-test's intentional EBREAK.

Install Make, Icarus Verilog, Python 3 and RV32E-capable RISC-V GCC/binutils.
Run `make test alu-test`, or set `CROSS` to a custom toolchain prefix.
Run `make perf-test` to build the same self-test with `-O2 -funroll-loops`.
See [design and board setup](docs/info.md) for programming and power-cycle
steps. The [GF26E SPI SRAM instructions](docs/bring-up.md) describe the
older submitted silicon.
