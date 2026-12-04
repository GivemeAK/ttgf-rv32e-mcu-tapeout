# GF26E board bring-up

This procedure is for the submitted RV32E MCU revision `6efb5d8`. It requires
a 23LC512-compatible single-SPI SRAM and a host with access to the Tiny
Tapeout reset control and bidirectional pins. Confirm the delivered board
revision and its Pmod pinout before wiring. The Tiny Tapeout QSPI Flash/PSRAM
Pmod has different memory and routing from this design.

| ASIC logical signal | External connection |
|---|---|
| `uio[0]` | SRAM active-low CS with pull-up |
| `uio[1]` | SRAM SCK |
| `uio[2]` | SRAM SI |
| `uio[3]` | SRAM SO |
| `uio[4]` | Logic-level UART receiver or analyzer |
| `uio[5]` | HALTED status |
| `uio[6]` | Nonzero stop reason, including intentional EBREAK |

1. Power the SRAM at the confirmed interface voltage, use a common ground,
   and wire the device's remaining pins according to its datasheet.
2. Select the MCU macro. Enable the 4 MHz ASIC clock and keep reset low for
   several clock edges before the host takes ownership of SPI. Keep the host
   pins attached to UART and status outputs in input mode.
3. Use SPI mode 0 to set the SRAM mode register to sequential mode. Read the
   mode register back. Write `build/selftest.bin` at address zero and read
   it back byte-for-byte while the ASIC is still held in reset.
4. Raise CS, switch the host's CS, SCK and MOSI pins to high impedance, then
   release ASIC reset. The first ASIC transaction should be a READ from
   address zero. Keep the host from driving those pins while the ASIC runs.
5. Capture UART at 115200 baud, 8N1. The expected line is
   `RV32E SELFTEST PASS`. HALTED and the nonzero-stop flag then assert due
   to the intentional EBREAK. Require the full UART line to declare success.

Board connection and bus handoff have not yet been exercised on physical
hardware. Save the first SPI transaction and UART output for diagnosis.

References: [23LC512 datasheet](https://ww1.microchip.com/downloads/aemDocuments/documents/OTH/ProductDocuments/DataSheets/20005155B.pdf),
[ETR board guide](https://www.tinytapeout.com/guides/get-started-demoboard-etr/),
and [official QSPI Pmod routing](https://www.tinytapeout.com/guides/configure-flash-qspi-pmod/).
