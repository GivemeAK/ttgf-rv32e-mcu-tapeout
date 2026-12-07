# GF26E board bring-up

This procedure targets Rivulet as submitted for GF26E. It requires the
official Tiny Tapeout QSPI Flash/PSRAM Pmod with a W25Q128JV-compatible
16 MiB Flash and an APS6404L-compatible PSRAM. Do not substitute the
23LC512 single-SPI SRAM used by the earlier prototype.

Confirm the delivered board revision and continuity before applying power.
The board must use 3.3 V logic and provide an 8 MHz project clock.

| ASIC signal | External connection |
|---|---|
| `clk` | 8 MHz project clock |
| `rst_n` | Active-low Tiny Tapeout reset |
| `ena` | Tiny Tapeout design enable |
| `uio[0]` | Flash active-low CS |
| `uio[1]` | QSPI IO0 |
| `uio[2]` | QSPI IO1 |
| `uio[3]` | 4 MHz QSPI SCK |
| `uio[4]` | QSPI IO2 |
| `uio[5]` | QSPI IO3 |
| `uio[6]` | PSRAM A active-low CS |
| `uio[7]` | PSRAM B active-low CS, held high |
| `ui[0]` | HALT_REQUEST, hold low for normal boot |
| `ui[3]` | UART RX, host TX to ASIC |
| `ui[4]` | DEBUG_SELECT0 |
| `ui[5]` | DEBUG_SELECT1 |
| `ui[6]` | DEBUG_SELECT2 |
| `ui[7]` | DEBUG_VIEW, hold low for normal UART/GPIO output |
| `uo[4]` | UART TX, ASIC to host RX |
| `uo[5]` | HALTED status |
| `uo[6]` | Any nonzero stop reason |

The UART is compiled for 115200 baud, 8N1. It is a synthesis parameter,
not a runtime-configurable register in this revision.

1. Keep the ASIC disabled and in reset. The host may then drive the shared
   QSPI pins without contention.
2. Use the host to verify both memory devices are present. Confirm that the
   Flash is a W25Q128JV-class device, enable its QE status bit, and verify
   the first APS6404L PSRAM responds at the expected voltage.
3. Program `build/selftest.bin` at Flash address zero and read it back
   byte-for-byte.
4. Check with a meter or scope that the QSPI Pmod is powered, shares ground,
   and has pull-ups on the four QSPI data lines and the Flash CS line.
5. Put the host's Flash CS, SCK and all four data pins in high impedance.
   Hold `ui[0]` and `ui[7]` low.
   Enable the ASIC, keep reset low for several clock edges, then release
   reset. Do not drive the shared QSPI bus while the MCU owns it.
6. The first ASIC activity should be the PSRAM reset sequence, followed by
   QSPI instruction fetches from Flash.
7. Capture `uo[4]` at 115200 baud, 8N1. Success requires the complete text
   `RV32E SELFTEST PASS\n`. HALTED and the nonzero-stop flag then assert
   because the firmware ends with an intentional EBREAK.

If the design halts immediately, verify Flash offset zero, the Flash QE bit,
Pmod part numbers, power sequencing, reset polarity and shared-bus
contention. Record the first QSPI transaction, the longest PSRAM CS-low
pulse and the complete UART waveform for diagnosis.

For a fault other than the intentional final EBREAK, the ASIC sends a
16-byte post-mortem packet beginning with `A5 5A 01`. Decode the final XOR
checksum before trusting the packet. It contains the fault code, PC,
instruction and last memory address.

For a core that is running but appears stuck, first raise `ui[7]` and inspect
the debug byte mux described in `docs/info.md`. If the PC continues changing,
raise `ui[0]` to pause at the next instruction boundary. Keep `ui[7]` low
while capturing normal UART output.

The RTL and post-layout gate-level regressions pass, but the physical ASIC
and delivered Pmod combination cannot be exercised until silicon arrives.

References: [official QSPI Pmod guide](https://www.tinytapeout.com/guides/configure-flash-qspi-pmod/)
and [Tiny Tapeout demo board guide](https://www.tinytapeout.com/guides/get-started-demoboard-etr/).
