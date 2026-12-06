# Rivulet verification plan

## Scope

This assessment covers the GF26E 3x2-tile revision at RTL commit
`85c20db`, running at an 8 MHz project clock. The SoC boots from the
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
| QSPI Flash cold boot and UART | Pass |
| UART RX, GPIO and cycle counter | Pass |
| Optimized firmware build | Pass |
| Timer interrupt, UART interrupt and `ecall` task switch | Pass |
| Post-PnR gate-level SoC tests | Pass in cell unit-delay mode |
| GF180 GDS | Pass |
| Tiny Tapeout precheck | Pass |
| Synthesized standard-cell area | 193,368.6 um^2 |
| Setup and hold violations | 0 |
| Detailed-routing DRC | 0 |
| Antenna violations | 0 |
| LVS errors | 0 |
| Magic DRC errors | 0 |
| Critical disconnected pins | 0 |
| Power-grid violations | 0 |

The latest successful GDS run is:
https://github.com/GivemeAK/ttgf-rv32e-mcu/actions/runs/47642945132

## Risk assessment

### Logic

The directed tests cover the implemented ISA surface, control flow, memory
operations, external-memory boot, peripherals, and the main trap paths.
This is useful release evidence for a small core.

It is not equivalent to an ISA compliance suite. The largest remaining
logic risk is an untested instruction, register, alignment, or interrupt
corner case. The current trap support recovers from timer, UART and
`ecall` events. Illegal instructions, misaligned access and bus errors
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

Debug visibility is limited. The design offers UART TX/RX, a small GPIO
port, HALTED, and one aggregate FAULT pin. There is no JTAG or trace
interface. Boot depends on external Flash, external PSRAM and the QSPI
controller before useful firmware output is possible.

The 115200 baud UART rate is fixed at synthesis time. A runtime divisor is
not currently exposed, so changing baud requires rebuilding the design.

### RTOS readiness

The design now has the essential mechanism for a small preemptive
scheduler: a machine timer interrupt, UART interrupt, `ecall`, a saved
return PC, trap entry and `mret`. A two-task test proves timer preemption,
UART delivery and context switching.

A pinned upstream FreeRTOS port has not yet been completed. Thread stacks
use external PSRAM, so switch latency and stack-use measurements matter
more than a simple "kernel started" result.

## Tests to add

### P0: highest value before relying on silicon

1. Add boot-stage markers on GPIO so a scope can distinguish reset release,
   first instruction fetch, PSRAM reset, data copy and UART initialization.
2. Add reset stress tests at every core state and while a QSPI transaction
   is active. Require the bus to return to high impedance after every reset.
3. Add random memory tests for byte, halfword and word masks, address
   uniqueness, unaligned accesses, and Flash/PSRAM boundary addresses.
4. Test simultaneous UART and timer requests, repeated timer wraps, UART
   overrun, and interrupt requests during `mret`.
5. Run the exact post-PnR netlist with the production cell timing models in
   a simulator that reliably annotates the generated SDF files.
6. Before powering the ASIC, verify the Pmod from the host: Flash JEDEC ID,
   QE status, PSRAM identity, write/read patterns, and shared-pin handoff.

### P1: verification-grade logic confidence

1. Run a constrained RV32E compliance suite.
2. Compare randomized instruction streams against Spike or another RV32E
   reference model.
3. Use formal checks for legal FSM states, immutable `x0`, aligned PCs,
   stable bus requests while `ready` is low, CSR access rules and trap
   entry/return behavior.
4. Add assertions that Flash and both PSRAM chip selects are mutually
   exclusive and that no write can target Flash.

### P1: RTOS

1. Pin a FreeRTOS release and document every port change.
2. Use static allocation and external PSRAM stacks.
3. Stress create/delete, queue, semaphore, timer and context-switch paths.
4. Measure interrupt entry, scheduler tick, context-switch and longest
   interrupt-masked interval in cycles.
5. Add stack painting and overflow checks before describing the MCU as
   generally RTOS-capable.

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

The standard-cell-area metric is 193,368.6 um^2. Placement and routing
checks pass, but reports still count unconstrained maximum-slew and
maximum-capacitance warnings. These are non-fatal in the current
Tiny Tapeout flow and should be reviewed before a future larger revision.

No simulation can prove an unassembled board. First boot must use the
host-side memory checks, bus contention checks and staged UART capture
described in [bring-up.md](bring-up.md).
