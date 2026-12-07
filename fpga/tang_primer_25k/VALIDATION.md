# Tang Primer 25K hardware validation

Validation date: 2026-12-08 (Asia/Shanghai)

Source baseline:
`c8a8cdcf8972d9d5a9046f25f406b734769b23bf` plus the FPGA validation and
stackless startup diagnostics documented here. The harness does not alter the
submitted silicon RTL.

| Source | SHA256 |
|---|---|
| `src/rv32e_core.v` | `b7ca5e1e89f1c9b9cb93c5984a1af4fa056ba26159b126ed23b1729be8be8b94` |
| `src/rv32e_mcu.v` | `c04592fd2229a842816473bcb08117184064eeada866309ba46b49ee4cca1c99` |
| `src/debug_uart_packet.v` | `d760e2fc9bdf2e33d9d5dd9323618bdd3eedcb763a82e916499d90032d017f4a` |
| `src/qspi_memory.v` | `c43f2fcf8792b6e669a645ed639da975060b50271b9005ae34c9f816ecf08a42` |
| `src/uart_tx.sv` | `be019f4c8cde9b319d17e845b36f77f5b48532a9b04de9c1621c0099473c59f4` |
| `src/uart_rx_fpga.v` | `16eb820b16807b899669348d19ef8ae655fd19ce3dac1f115f5d937ece2a0dda` |
| `src/qspi_slave_model.v` | `4bf0e8ba256706a2cf37ca17426ffcdd250e70ebd8a289d9c3fe55ead9ed2039` |
| `src/rv32e_fpga_soc.v` | `5e22d17788ee4105aed80bf3e32e605b6a69670d4579eea280435f0822805734` |
| `src/tang_primer_25k_top.v` | `02015ecdfc8e10734bf38424152f60258b7d0b07d694a442ab084037ed753a98` |
| `src/boot_rom.v` | `ee46e8c6971b845b02c5ae29be48e9f7070732b54fc265c6357445024f100791` |
| `sdk/start.S` | `56aec9a7ad1a970dc6284e798fee1f3ad8da2c1ab763d716ea726971cee7839b` |
| `sdk/memory.ld` | `4e65c0b1068f167c393e08330e1cab0bd7bc75c19e357641346f5fb5860684a4` |
| `fpga/tang_primer_25k/fpga.ld` | `5ab6769b0dc7fc314d74c4f7604f20a598728ddd1171814e6eec0c958751a6f3` |
| `test/bringup_post.c` | `4dbdcdf4629cb9d92c7ca96d2a96d0ddd31e550ba04d751e1f60df431678a98e` |
| `fpga/qspi_pmod/preflight.py` | `42231b5fcd90ba8258a2145b06bc72b4280834396c7b8cd6b0ef8b9e066bef23` |

## Configuration

| Item | Value |
|---|---|
| Board | Sipeed Tang Primer 25K |
| FPGA | GW5A-LV25MG121NC1/I0 |
| System clock | 50 MHz, onboard `E2` oscillator |
| Reset | Active-high `H11` button |
| UART | 115200 baud, 8N1, RX `B3`, TX `C3` |
| Host serial channel | COM10 |
| Toolchain | Gowin EDA Education 1.9.11.03 |
| Download operation | Volatile SRAM program |

The FPGA harness instantiates the production `qspi_memory` controller. A
synthesisable device model supplies a 64 KiB Flash image and 64 KiB PSRAM and
implements the Flash/PSRAM command and transfer timing.

## Results

| Test | Simulation | Gowin PnR | Hardware |
|---|---|---|---|
| Full QSPI cold boot, line cache, PSRAM reset and UART | Pass | Pass | Pass |
| Stackless `FRDBS` firmware POST | Pass | Pass | Pass |
| Timer interrupt, UART interrupt and `ecall` task switching | Pass | Pass | Pass |
| 8 KiB word sweep plus half-word and byte-mask RAM test | Pass | Pass | Pass |
| Blank-Flash fault diagnosis | Pass | Pass | Pass |
| Stuck-PSRAM fault diagnosis | Pass | Pass | Pass |
| Fatal-fault post-mortem UART packet | Pass | Pass | Pass |
| Debug HALT_REQUEST boundary and resume | Pass | N/A | Not exposed by Tang target |
| PSRAM precheck before C runtime and stack | Pass | Pass | Pass |
| 50 MHz timing closure | N/A | Pass | Pass |
| UART hardware output | Pass | N/A | Pass |

The IRQ hardware image received:

```text
RV32E SELFTEST PASS
```

after the host transmitted the expected `5Ah` UART byte.

The final default image produced a clean `RV32E SELFTEST PASS` record on
COM10. The automatic full-SoC reboot path remains enabled for repeated
bring-up captures.

The POST image completed every stage without a failure marker:

```text
FRDBSBOOT POST PASS
```

The RAM image separately printed:

```text
FPGA RAM TEST PASS
```

after sweeping 8 KiB and checking half-word and byte accesses through the
emulated QSPI PSRAM.

The blank-Flash fault image produced valid post-mortem packets:

```text
fault=1(illegal-instruction) pc=0x000000 instruction=0xffffffff memory=0x000000 state=4
```

The stuck-PSRAM image now halts through a stackless startup check and emits
one complete `PSRAM FAIL` message instead of repeatedly returning through a
corrupted stack in external PSRAM.

## Final implementation

| Resource | Usage | Utilization |
|---|---:|---:|
| Logic (LUT, ALU, ROM16) | 3,345 / 23,040 | 15% |
| Registers | 1,396 / 23,280 | 6% |
| CLS | 2,432 / 11,520 | 22% |
| BSRAM | 32 / 56 | 58% |
| I/O | 5 / 86 | 6% |

The final image's 50 MHz timing report has zero setup and hold violations.
The reported maximum system-clock frequency is 62.684 MHz.

All three volatile SRAM download operations completed successfully. No
persistent Flash was modified.

## Not covered

This test does not validate:

- The real W25Q128JV and APS6404L package AC timing.
- Physical QSPI Pmod level shifting, signal integrity, or cable assembly.
- Exact 8 MHz silicon frequency.
- Long-duration power, temperature, or repeated power-cycle behavior.

Those checks require the official QSPI Pmod and remain covered by the
silicon bring-up plan.
