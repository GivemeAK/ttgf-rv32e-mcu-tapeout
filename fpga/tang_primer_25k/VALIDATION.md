# Tang Primer 25K hardware validation

Validation date: 2026-12-07 (Asia/Shanghai)

Source baseline:
`3d019d69f40d0160f09d055b7b3f6da0f19d0cb6`. The FPGA harness is maintained
on `debug/qspi-fpga-harness` and does not alter the submitted silicon RTL.

| Source | SHA256 |
|---|---|
| `src/rv32e_core.v` | `f85775521384e2f260c0f11639a14a2be905511577c1fedc3eec9490797bcf95` |
| `src/qspi_memory.v` | `c43f2fcf8792b6e669a645ed639da975060b50271b9005ae34c9f816ecf08a42` |
| `src/uart_tx.sv` | `be019f4c8cde9b319d17e845b36f77f5b48532a9b04de9c1621c0099473c59f4` |
| `src/uart_rx_fpga.v` | `16eb820b16807b899669348d19ef8ae655fd19ce3dac1f115f5d937ece2a0dda` |
| `src/qspi_slave_model.v` | `4bf0e8ba256706a2cf37ca17426ffcdd250e70ebd8a289d9c3fe55ead9ed2039` |
| `src/rv32e_fpga_soc.v` | `0b07d22d5377d29a8329dc35576fec7133b6fd485bd150ab899993dc5d0fb43a` |
| `src/tang_primer_25k_top.v` | `02015ecdfc8e10734bf38424152f60258b7d0b07d694a442ab084037ed753a98` |
| `src/boot_rom.v` | `84b9b2f8427e3bcd71e375d7d9d8bb0c788ccaba07cc41daa6cdedcc23e5f3b3` |
| `sdk/start.S` | `b55a5fa5faba50a5bfe44cec31d012d2db1c4b76bee1b7b7aba657bb6e668759` |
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
| Blank-Flash fault diagnosis | Pass | N/A | Not injected in hardware |
| Stuck-PSRAM fault diagnosis | Pass | N/A | Not injected in hardware |
| 50 MHz timing closure | N/A | Pass | Pass |
| UART hardware output | Pass | N/A | Pass |

The IRQ hardware image received:

```text
RV32E SELFTEST PASS
```

after the host transmitted the expected `5Ah` UART byte.

The final default image repeated the same success banner twice during a
12-second capture, confirming the automatic full-SoC reboot path.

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

## Final implementation

| Resource | Usage | Utilization |
|---|---:|---:|
| Logic (LUT, ALU, ROM16) | 3,356 / 23,040 | 15% |
| Registers | 1,380 / 23,280 | 6% |
| CLS | 2,435 / 11,520 | 22% |
| BSRAM | 32 / 56 | 58% |
| I/O | 5 / 86 | 6% |

The POST-image 50 MHz timing report has zero setup and hold violations. The
reported maximum system-clock frequency is 52.237 MHz.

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
