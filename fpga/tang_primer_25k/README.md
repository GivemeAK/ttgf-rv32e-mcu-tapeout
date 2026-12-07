# Tang Primer 25K QSPI validation target

This target runs the Rivulet RV32E core on a Sipeed Tang Primer 25K. It
instantiates the production `qspi_memory` controller instead of bypassing it
with an internal processor memory.

A synthesisable QSPI device model supplies:

- a 64 KiB W25Q128-compatible Flash image
- a 64 KiB APS6404-compatible PSRAM
- `66h`/`99h` PSRAM reset commands
- `EBh` 1-4-4 reads
- `38h` 1-4-4 writes with byte/half-word/word masking

The controller therefore exercises command framing, address transfer, dummy
cycles, shared chip selects, read recovery, instruction-line caching and PSRAM
write masks. The project clock remains 50 MHz, so QSPI runs at 25 MHz. This is
more aggressive than the 8 MHz, 4 MHz QSPI silicon configuration.

At 50 MHz the UART is 115200 baud, 8N1. The onboard LED blinks while the CPU
is running and remains illuminated after the final `ebreak`. After
configuration the design waits about 1.34 s for the USB UART to enumerate,
then reboots the full SoC every four seconds so one-shot UART banners repeat
during bring-up.

Build and simulate from WSL:

```sh
make -C fpga/tang_primer_25k firmware
make -C fpga/tang_primer_25k simulate
make -C fpga/tang_primer_25k simulate-post
make -C fpga/tang_primer_25k simulate-irq
make -C fpga/tang_primer_25k simulate-ram
make -C fpga/tang_primer_25k simulate-faults
```

`simulate-faults` checks two bring-up diagnostics:

- a blank Flash halts at `PC=0` with illegal-instruction fault 1
- a stuck PSRAM produces one stackless `PSRAM FAIL` message and halts

The same two fault modes have also been injected on hardware by temporarily
changing `qspi_fault_mode` in `rv32e_fpga_soc.v`. The default bitstream leaves
that mode at `3'b000`.

`simulate-post` exercises the stackless early firmware POST. Its complete UART
record is:

```text
FRDBSBOOT POST PASS
```

The stage letters mean first Flash execution, PSRAM write/read, data copy,
BSS clear and stack write/read. A `!` identifies the failing stage.

Every firmware image performs a stackless PSRAM write/read check before
establishing the C stack. This prevents a broken external memory from
corrupting function return addresses and causing an uncontrolled reboot loop.

Build the FPGA bitstream from this directory:

```powershell
& "$env:GOWIN_ROOT\IDE\bin\gw_sh.exe" build.tcl
```

Program volatile FPGA SRAM, without modifying persistent configuration:

```powershell
$fs = (Resolve-Path "impl/pnr/tang_primer_25k.fs").Path
& "$env:GOWIN_ROOT\Programmer\bin\programmer_cli.exe" `
  --device GW5A-25A --operation_index 2 --fsFile $fs `
  --cable "USB Debugger A" --channel 0
```

Capture the onboard USB UART:

```powershell
python capture_uart.py --port COM10 --seconds 20
```

This validation covers the complete digital QSPI path. It does not cover the
real W25Q128JV and APS6404L package timing, Pmod connector, signal integrity or
power sequencing. Those checks still require the assembled silicon and QSPI
Pmod.

See [VALIDATION.md](VALIDATION.md) for the completed hardware evidence.
