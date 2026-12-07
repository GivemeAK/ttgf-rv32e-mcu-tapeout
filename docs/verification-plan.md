# Rivulet verification plan

## Scope

This assessment covers the GF26E 3x2-tile revision running at an 8 MHz
project clock. The SoC boots from the
official QSPI Flash/PSRAM Pmod, executes RV32E code from Flash, uses the
first APS6404L as writable memory, and provides UART, GPIO, timer and
trap support.

The Tiny Tapeout GDS flow uses Yosys, LibreLane and OpenROAD. The public
GDS and precheck results therefore validate the submitted RTL with those
tools and the GF180MCU PDK. Any separate Design Compiler run is additional
evidence and does not replace a passing Tiny Tapeout run.

## Current evidence

| Check | Result |
|---|---|
| RV32E core smoke test | Pass |
| Directed ALU vectors | 1,280 pass |
| Bounded core formal proof | Pass, 30 clock steps |
| Randomized RTL differential tests | Pass, 4 seeds |
| Independent Spike register comparison | Pass, 4 seeds |
| QSPI Flash cold boot and UART | Pass |
| QSPI mask, boundary, cache and aborted-transaction stress | Pass |
| QSPI mixed-width PSRAM traffic | Pass, 1,024 transactions |
| Reset interruption during QSPI transactions | Pass, 32 stress iterations |
| UART RX, GPIO and cycle counter | Pass |
| UART FIFO overrun, clear and mid-frame reset | Pass |
| Simultaneous timer and UART interrupt priority | Pass |
| Interrupt pending around `mret` | Pass, 14 timing phases |
| UART available-to-handler latency | 15 clocks |
| Debug HALT_REQUEST boundary and resume | Pass |
| Fatal-fault 16-byte UART post-mortem packet | Pass |
| Blank-Flash fault injection on Tang Primer 25K | Pass |
| Stuck-PSRAM fault injection on Tang Primer 25K | Pass |
| Stackless PSRAM precheck before C runtime | Pass |
| Optimized firmware build | Pass |
| Timer interrupt, UART interrupt and `ecall` task switch | Pass |
| Official FreeRTOS RV32E port | Pass, pinned V11.3.3 |
| Core execution benchmark | 15,009 cycles, previously 19,011 |
| PSRAM ordered-store benchmark | 14,027 cycles, previously 14,291 |
| Local GF180 mapped cell area | 187,452.5 um^2, previously 194,321.3 |
| Local GF180 post-synthesis gate-level SoC | Pass |
| Tang Primer 25K base, interrupt, and RAM hardware tests | Pass |
| Tang Primer 25K full QSPI controller/device-model hardware boot | Pass |
| Tang Primer 25K stackless `FRDBS` firmware POST | Pass |
| GF180 GDS for the revised RTL | Pass |
| Tiny Tapeout precheck for the revised RTL | Pass |
| Revised standard-cell area | 276,843 um^2 |
| Revised core utilization | 81.56% |
| Revised detailed-routing wirelength | 766,353 um |
| Revised detailed-routing DRC | 0 |
| Revised antenna violations | 0 |
| Revised LVS errors | 0 |
| Revised Magic DRC errors | 0 |
| Revised critical disconnected pins | 0 |
| Revised power-grid violations | 0 |
| Revised register-to-register setup and hold violations | 0 |

The current GF180 implementation completed synthesis, placement, clock-tree
synthesis, detailed routing, parasitic extraction, multi-corner timing, GDS
generation and Tiny Tapeout precheck at:

<https://github.com/GivemeAK/ttgf-rv32e-mcu-tapeout/actions/runs/47841231876>

The aggregate STA summary reports zero setup violations, zero hold violations,
and positive register-to-register setup slack of 18.553 ns at the worst
characterized corner. The runtime clock is 8 MHz, while the integration flow
applies tighter characterization limits.

The local mapped-area figures use Yosys 0.9 with the GF180MCU
`mcu7t5v0` typical library. They establish the relative effect of the
change but do not replace the Tiny Tapeout LibreLane/OpenROAD reports.

## Risk assessment

### Logic

The directed tests cover the implemented ISA surface, control flow, memory
operations, external-memory boot, peripherals, and the main trap paths.
The random streams are also compared against Spike. This is useful release
evidence for a small core.

It is not equivalent to a complete ISA compliance suite. The largest
remaining logic risk is an untested instruction, register, alignment, or
interrupt corner case. The current trap support recovers from timer, UART
and `ecall` events. Illegal instructions, misaligned access and bus errors
still stop the core.

### Interfaces

The logical pin mapping is consistent between `info.yaml`, the top-level
wrapper, and the SoC testbench. The tests check that the bidirectional bus
is released while disabled and in reset, and that memories are not touched
before their power-up delay.

The physical Pmod, connector direction, pull-ups, signal integrity and
shared-bus handoff cannot be tested until the board and silicon arrive.
The QSPI Pmod must contain the expected W25Q128JV and APS6404L devices.
Flash QE must be enabled before boot.

### Implementation flow

The exact RTL revision completes synthesis, placement, clock-tree
synthesis, detailed routing, parasitic extraction, multi-corner STA,
GDS generation, DRC, LVS, antenna checks and precheck.

This establishes manufacturing-rule correctness. It does not prove that
the assembled board, memories and clock/reset system will work.

### Firmware and debugging

The normal, peripheral, optimized and scheduler firmware pass in RTL and
at the post-PnR gate level. This is enough to expect a successful boot
when the external memories and board are correct.

The release candidate adds a synchronized instruction-boundary
`HALT_REQUEST` and a TX-only post-mortem packet. The packet observes the
core's existing halted state and uses the same UART transmitter without
duplicating the PC, instruction or address registers or adding a wide
debug-output mux.

The custom timing constraints model `ena` and `rst_n` as asynchronous
control inputs. The host sequence in `bring-up.md` enables the ASIC before
releasing reset, so these control paths have no synchronous timing
relationship to the project clock.

There is still no JTAG or trace buffer. Boot remains dependent on external
Flash, external PSRAM and the QSPI controller. The stackless firmware POST
prints `F`, `R`, `D`, `B` and `S` stage markers before ordinary C runtime
services are required.

The 115200 baud UART rate is fixed at synthesis time. A runtime divisor is
not currently exposed, so changing baud requires rebuilding the design.

### RTOS readiness

The pinned upstream FreeRTOS V11.3.3 RISC-V port starts successfully.
Producer and consumer tasks exchange checksummed queue items, timer ticks
drive the scheduler, `ecall` drives context switches, and FreeRTOS stack
painting remains intact. Worker stacks are in external PSRAM, so actual
silicon latency will remain a bring-up measurement.

## Remaining release checks

1. Run the exact revised post-PnR netlist with production cell timing. The
   current Icarus installation does not reliably annotate the generated
   GF180 SDF cell paths.
2. Add boot-stage markers on GPIO so a scope can distinguish reset release,
   first instruction fetch, PSRAM reset, data copy and UART initialization.
3. Before powering the ASIC, verify the Pmod from the host: Flash JEDEC ID,
   QE status, PSRAM identity, write/read patterns, and shared-pin handoff.

### P2: silicon bring-up and soak

1. Measure clock frequency, reset timing, QSPI SCK, CS spacing and data
   setup/hold at the package pins.
2. Capture the first Flash command and the complete PSRAM reset sequence.
3. Run the memory test from Flash and PSRAM for millions of mixed reads and
   writes.
4. Stream long UART messages while the timer interrupt and task switching
   remain active.
5. Repeat boot and reset hundreds of times, including abrupt power cycles.
6. Record current consumption and repeat at the board's available voltage
   and temperature extremes.

## Current gaps

The Icarus functional cell models pass the post-PnR netlist, but their SDF
pin matching is not sufficient for a trustworthy timing simulation. The
OpenSTA multi-corner result has no setup or hold violations, with positive
slack at every reported corner. A second timing simulator remains useful.

The standard-cell-area metric is 276,843 um^2. Placement and routing
checks pass, but reports still count unconstrained maximum-slew and
maximum-capacitance warnings. These are non-fatal in the current
Tiny Tapeout flow and should be reviewed before a future larger revision.

No simulation can prove an unassembled board. First boot must use the
host-side memory checks, bus contention checks and staged UART capture
described in [bring-up.md](bring-up.md).
