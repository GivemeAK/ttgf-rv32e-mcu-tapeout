# QSPI Pmod host preflight

Run this test while the ASIC is disabled and the first-party or equivalent
QSPI Pmod is connected to the ETR demoboard BIDIR header.

1. Open Tiny Tapeout Commander in Chrome or Edge.
2. Connect to the demoboard and select the chip ROM.
3. Open the MicroPython REPL.
4. Paste [preflight.py](preflight.py).
5. Confirm the final line is `QSPI PMOD PREFLIGHT PASS`.
6. Flash `build/selftest.bin` and read it back with Tiny Tapeout Flasher.
7. Re-enable the Rivulet project, release reset and capture UART.

The preflight verifies:

- the ETR RP2350 QSPI pin mapping
- W25Q128 Flash identity
- Flash Quad Enable and ready state
- a nonblank firmware image at Flash address zero
- APS6404 PSRAM A reset and deterministic read/write patterns
- PSRAM boundary addresses up to `0x7ffff8`

The script does not erase or program Flash. RAM B is held deselected because
the submitted Rivulet design uses PSRAM A only.
