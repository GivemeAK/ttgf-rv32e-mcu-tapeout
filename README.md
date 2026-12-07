# Rivulet: A QSPI-Native RV32E MCU

The 8 MHz Rivulet RV32E MCU boots from W25Q128JV Flash on the official Tiny Tapeout QSPI
Pmod. A two-entry instruction cache keeps adjacent 8-byte Flash lines resident
while executing short loops. The first APS6404L is used as PSRAM. Firmware
survives power-off in Flash. The SDK reconstructs its writable data in PSRAM
after every reset. A periodic machine timer, UART interrupt, and `ecall`
software trap provide the minimum architectural support for a preemptive
bare-metal scheduler.

| Address | Function |
|---|---|
| 0x00000000-0x00FFFFFF | 16 MiB Flash, read only, reset vector at zero |
| 0x01000000-0x017FFFFF | 8 MiB PSRAM A |
| 0x10000000 / 0x10000004 | UART TX byte / ready |
| 0x10000010 / 0x10000014 | GPIO output / input |
| 0x10000020 | Cycle count |
| 0x10000028 | Machine timer acknowledge (write any word) |
| 0x1000002C | One-shot timer compare value, low 16 bits of the cycle counter |
| 0x10000030 | Timer status; bit 0 armed, bit 1 pending. Write bit 0 to arm or clear bit 0 to disarm |
| 0x10000040 / 0x10000044 | MCU status / last fault PC |

GPIO outputs use bits 0-3 and 7. Output pins 4-6 are UART TX, HALTED,
and FAULT. FAULT also asserts on the self-test's intentional EBREAK.

The programmable compare is a one-shot extension. With neither compare
armed, the reset-compatible machine timer continues to tick every 65,536
clocks, preserving the existing FreeRTOS port. Writing a 16-bit compare
value followed by a status write with bit 0 set creates a programmable
one-shot interrupt. The compare matches the low 16 bits of the free-running
cycle counter, so firmware can schedule any interval below 8.192 ms at
8 MHz and chain multiple events for longer delays.

The MCU latches the PC of the most recent hard fault or EBREAK. Firmware can
read `MCU_STATUS` and `FAULT_PC` after recoverable traps, or report the two
registers through a debug image before reset.

The machine-trap interface implements the small subset of the RISC-V
privileged CSRs needed by the scheduler. `mtvec` is fixed at `0x10`, `mie`
selects machine timer or external UART interrupts, and `mepc`, `mcause`, and
`mip` follow their usual formats. Timer interrupts report cause
`0x80000007`, UART interrupts report cause `0x8000000b`, and `ecall` reports
cause 11.

Install Make, Icarus Verilog, Python 3 and RV32E-capable RISC-V GCC/binutils.
Run `make test alu-test`, or set `CROSS` to a custom toolchain prefix.
Run `make irq-test` for the preemptive dual-task timer, UART, and `ecall`
regression.
Run `make timer-compare-test fault-capture-test` for programmable timer
and fault-recorder regressions.
Run `make perf-test` to build the same self-test with `-O2 -funroll-loops`.
Run `make formal-test random-diff-test qspi-stress-test uart-rx-test` for
the bounded formal, randomized ISA, QSPI and UART stress suites.
Run `make freertos-test` to build and run the pinned FreeRTOS V11.3.3
producer/consumer, timer-tick and stack-painting regression.
See [design and board setup](docs/info.md) for programming and power-cycle
steps. The [GF26E QSPI Pmod bring-up guide](docs/bring-up.md) covers the
current Flash/PSRAM pinout and shared-bus handoff. The
[verification plan](docs/verification-plan.md) records current evidence and
remaining pre-silicon and bring-up tests.
