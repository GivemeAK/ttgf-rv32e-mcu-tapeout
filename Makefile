CROSS ?= riscv64-unknown-elf-
BUILD ?= build
FIRMWARE_CPPFLAGS ?=
FIRMWARE_OPT ?= -Os
SIM_ARGS ?=
ARCH = -march=rv32e -mabi=ilp32e
ARCH_EXTRA ?=
IRQ_ARCH ?= -march=rv32e_zicsr -mabi=ilp32e
IRQ_ARCH_EXTRA ?=
FREERTOS_DIR ?= build/FreeRTOS-Kernel
FREERTOS_TAG ?= V11.3.3
FREERTOS_ARCH ?= $(IRQ_ARCH)
FREERTOS_EXTRA_CFLAGS ?=
SPIKE ?= build/riscv-isa-sim/build-spike/spike
SPIKE_MARCH ?= rv32e
RTL = src/rv32e_core.v src/qspi_memory.v src/rv32e_mcu.v src/uart_tx.sv src/uart_rx.sv src/tt_um_sherlock_rv32e.v

.PHONY: test irq-test core-test alu-test formal-test random-diff-test \
	spike-diff-test uart-rx-test qspi-stress-test reset-stress-test irq-boundary-test \
	csr-immediate-test core-benchmark-test memory-benchmark-test irq-priority-test \
	timer-compare-test fault-capture-test uart-stress-test freertos-test \
	gate-test peripheral-test perf-test
test: core-test $(BUILD)/selftest.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/soc-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/soc-test +image=$(BUILD)/selftest.hex +size=$$(wc -l < $(BUILD)/selftest.hex) $(SIM_ARGS)

peripheral-test:
	$(MAKE) test BUILD=$(BUILD)/peripherals FIRMWARE_CPPFLAGS=-DPERIPHERAL_SELFTEST SIM_ARGS=+peripherals

irq-test: $(BUILD)/irq-test.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/irq-sim $(RTL) test/soc_tb.sv
	vvp $(BUILD)/irq-sim +image=$< +size=$$(wc -l < $<) +irq

$(BUILD)/irq-test.elf: sdk/start.S test/irq_vectors.S test/irq_tasks.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(IRQ_ARCH) $(IRQ_ARCH_EXTRA) $(FIRMWARE_OPT) -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld $(filter-out %.ld,$^) -o $@

$(BUILD)/irq-priority.elf: sdk/start.S test/irq_vectors.S test/irq_priority.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(IRQ_ARCH) $(IRQ_ARCH_EXTRA) $(FIRMWARE_OPT) -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld $(filter-out %.ld,$^) -o $@

$(BUILD)/uart-stress.elf: sdk/start.S test/irq_vectors.S test/uart_stress.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(IRQ_ARCH) $(IRQ_ARCH_EXTRA) $(FIRMWARE_OPT) -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld $(filter-out %.ld,$^) -o $@

perf-test:
	$(MAKE) test BUILD=$(BUILD)/perf FIRMWARE_OPT="-O2 -funroll-loops"

core-test: | $(BUILD)
	iverilog -g2012 -s core_tb -o $(BUILD)/core-test src/rv32e_core.v test/core_tb.sv
	vvp $(BUILD)/core-test

alu-test: | $(BUILD)
	python3 test/alu_vectors.py $(BUILD)/audit
	iverilog -g2012 -s alu_vectors_tb -o $(BUILD)/alu-test src/rv32e_core.v test/alu_vectors_tb.sv
	vvp $(BUILD)/alu-test +vectors=$(BUILD)/audit

formal-test: | $(BUILD)
	yosys -Q -p "read_verilog -formal -sv -DFORMAL src/rv32e_core.v test/core_formal.sv; prep -top core_formal; flatten; async2sync; sat -seq 30 -prove-asserts -verify"

random-diff-test: | $(BUILD)
	python3 test/random_diff.py --output $(BUILD)/random-diff --count 4
	iverilog -g2012 -s random_core_tb -o $(BUILD)/random-core-test src/rv32e_core.v test/random_core_tb.sv
	for seed in 0 1 2 3; do vvp $(BUILD)/random-core-test +dir=$(BUILD)/random-diff/seed-$$seed; done

core-benchmark-test: | $(BUILD)
	iverilog -g2012 -s core_benchmark_tb -o $(BUILD)/core-benchmark-test src/rv32e_core.v test/core_benchmark_tb.sv
	vvp $(BUILD)/core-benchmark-test

memory-benchmark-test: $(BUILD)/memory_benchmark.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/memory-benchmark-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/memory-benchmark-test +image=$< +size=$$(wc -l < $<) +memory-benchmark

timer-compare-test: $(BUILD)/timer_compare.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/timer-compare-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/timer-compare-test +image=$< +size=$$(wc -l < $<) +timer-compare

fault-capture-test: $(BUILD)/fault_capture_test.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/fault-capture-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/fault-capture-test +image=$< +size=$$(wc -l < $<) +fault-capture

spike-diff-test: random-diff-test
	python3 test/spike_diff.py --random-dir $(BUILD)/random-diff --spike $(SPIKE) --march $(SPIKE_MARCH) --count 4

uart-rx-test: | $(BUILD)
	iverilog -g2012 -s uart_rx_tb -o $(BUILD)/uart-rx-test src/uart_rx.sv test/uart_rx_tb.sv
	vvp $(BUILD)/uart-rx-test

qspi-stress-test: | $(BUILD)
	iverilog -g2012 -s qspi_stress_tb -o $(BUILD)/qspi-stress-test src/qspi_memory.v test/qspi_stress_tb.sv
	vvp $(BUILD)/qspi-stress-test

reset-stress-test: $(BUILD)/selftest.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/reset-stress-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/reset-stress-test +image=$(BUILD)/selftest.hex +size=$$(wc -l < $(BUILD)/selftest.hex) +reset-stress

irq-boundary-test: | $(BUILD)
	iverilog -g2012 -s irq_boundary_tb -o $(BUILD)/irq-boundary-test src/rv32e_core.v test/irq_boundary_tb.sv
	vvp $(BUILD)/irq-boundary-test

csr-immediate-test: | $(BUILD)
	iverilog -g2012 -s csr_immediate_tb -o $(BUILD)/csr-immediate-test src/rv32e_core.v test/csr_immediate_tb.sv
	vvp $(BUILD)/csr-immediate-test

irq-priority-test: $(BUILD)/irq-priority.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/irq-priority-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/irq-priority-test +image=$< +size=$$(wc -l < $<) +irq-priority

uart-stress-test: $(BUILD)/uart-stress.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/uart-stress-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/uart-stress-test +image=$< +size=$$(wc -l < $<) +uart-stress

$(FREERTOS_DIR)/include/FreeRTOS.h:
	git clone --depth 1 --branch $(FREERTOS_TAG) \
		https://github.com/FreeRTOS/FreeRTOS-Kernel.git $(FREERTOS_DIR)

$(BUILD)/freertos-portasm.o: \
		$(FREERTOS_DIR)/include/FreeRTOS.h \
		$(FREERTOS_DIR)/portable/GCC/RISC-V/portASM.S | $(BUILD)
	# The upstream RV32E macro still names t3 while restoring mstatus.
	$(CROSS)gcc $(FREERTOS_ARCH) -D__riscv_32e=1 -Dt3=t0 \
		-Itest/freertos \
		-I$(FREERTOS_DIR)/include \
		-I$(FREERTOS_DIR)/portable/GCC/RISC-V \
		-I$(FREERTOS_DIR)/portable/GCC/RISC-V/chip_specific_extensions/RISCV_no_extensions \
		-c $(FREERTOS_DIR)/portable/GCC/RISC-V/portASM.S -o $@

$(BUILD)/freertos.elf: \
		test/freertos/start.S test/freertos/main.c test/freertos/runtime.c \
		test/freertos/FreeRTOSConfig.h $(BUILD)/freertos-portasm.o \
		$(FREERTOS_DIR)/include/FreeRTOS.h | $(BUILD)
	$(CROSS)gcc $(FREERTOS_ARCH) $(FREERTOS_EXTRA_CFLAGS) -Os \
		-Wall -Wextra -ffreestanding -fno-builtin -fno-pic -mno-relax \
		-msmall-data-limit=0 -ffunction-sections -fdata-sections \
		-nostdlib -Wl,--gc-sections,--no-relax,-T,sdk/memory.ld \
		-D__riscv_32e=1 \
		-Itest/freertos -Itest/freertos/include \
		-I$(FREERTOS_DIR)/include \
		-I$(FREERTOS_DIR)/portable/GCC/RISC-V \
		-I$(FREERTOS_DIR)/portable/GCC/RISC-V/chip_specific_extensions/RISCV_no_extensions \
		test/freertos/start.S test/freertos/main.c test/freertos/runtime.c \
		$(FREERTOS_DIR)/tasks.c $(FREERTOS_DIR)/queue.c $(FREERTOS_DIR)/list.c \
		$(FREERTOS_DIR)/portable/GCC/RISC-V/port.c \
		$(BUILD)/freertos-portasm.o \
		$(FREERTOS_DIR)/portable/MemMang/heap_4.c \
		-o $@

freertos-test: $(BUILD)/freertos.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/freertos-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/freertos-test +image=$< +size=$$(wc -l < $<) +freertos

GF_MODELS = $(PDK_ROOT)/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu7t5v0/verilog
gate-test: $(BUILD)/selftest.hex
	iverilog -g2012 -DGL_TEST -DFUNCTIONAL '-DUNIT_DELAY=#1' \
		-s soc_tb -o $(BUILD)/gate-test "$(GF_MODELS)/primitives.v" \
		"$(GF_MODELS)/gf180mcu_fd_sc_mcu7t5v0.v" "$(NETLIST)" test/soc_tb.sv
	vvp $(BUILD)/gate-test +image=$(BUILD)/selftest.hex +size=$$(wc -l < $(BUILD)/selftest.hex) $(SIM_ARGS)

$(BUILD):
	mkdir -p $@

$(BUILD)/selftest.elf: sdk/start.S sdk/selftest.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(FIRMWARE_CPPFLAGS) $(ARCH) $(ARCH_EXTRA) $(FIRMWARE_OPT) -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld sdk/start.S sdk/selftest.c -o $@

$(BUILD)/memory_benchmark.elf: sdk/start.S test/memory_benchmark.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(FIRMWARE_CPPFLAGS) $(ARCH) $(ARCH_EXTRA) $(FIRMWARE_OPT) -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld sdk/start.S test/memory_benchmark.c -o $@

$(BUILD)/timer_compare.elf: sdk/start.S test/timer_compare.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(FIRMWARE_CPPFLAGS) $(ARCH) $(ARCH_EXTRA) $(FIRMWARE_OPT) -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld sdk/start.S test/timer_compare.c -o $@

$(BUILD)/fault_capture_test.elf: sdk/start.S test/fault_capture_test.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(FIRMWARE_CPPFLAGS) $(ARCH) $(ARCH_EXTRA) $(FIRMWARE_OPT) -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld sdk/start.S test/fault_capture_test.c -o $@

$(BUILD)/%.hex: $(BUILD)/%.elf
	$(CROSS)objcopy -O binary $< $(basename $@).bin
	python3 -c "from pathlib import Path; data = Path('$(basename $@).bin').read_bytes(); print(''.join(f'{byte:02x}\\n' for byte in data), end='')" > $@
