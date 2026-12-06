CROSS ?= riscv64-unknown-elf-
BUILD ?= build
FIRMWARE_CPPFLAGS ?=
FIRMWARE_OPT ?= -Os
SIM_ARGS ?=
ARCH = -march=rv32e -mabi=ilp32e
IRQ_ARCH ?= -march=rv32e_zicsr -mabi=ilp32e
RTL = src/rv32e_core.v src/qspi_memory.v src/rv32e_mcu.v src/uart_tx.sv src/uart_rx.sv src/tt_um_sherlock_rv32e.v

.PHONY: test irq-test core-test alu-test gate-test peripheral-test perf-test
test: core-test $(BUILD)/selftest.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/soc-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/soc-test +image=$(BUILD)/selftest.hex +size=$$(wc -l < $(BUILD)/selftest.hex) $(SIM_ARGS)

peripheral-test:
	$(MAKE) test BUILD=$(BUILD)/peripherals FIRMWARE_CPPFLAGS=-DPERIPHERAL_SELFTEST SIM_ARGS=+peripherals

irq-test: $(BUILD)/irq-test.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/irq-sim $(RTL) test/soc_tb.sv
	vvp $(BUILD)/irq-sim +image=$< +size=$$(wc -l < $<) +irq

$(BUILD)/irq-test.elf: sdk/start.S test/irq_vectors.S test/irq_tasks.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(IRQ_ARCH) $(FIRMWARE_OPT) -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld $(filter-out %.ld,$^) -o $@

perf-test:
	$(MAKE) test BUILD=$(BUILD)/perf FIRMWARE_OPT="-O2 -funroll-loops"

core-test: | $(BUILD)
	iverilog -g2012 -s core_tb -o $(BUILD)/core-test src/rv32e_core.v test/core_tb.sv
	vvp $(BUILD)/core-test

alu-test: | $(BUILD)
	python3 test/alu_vectors.py $(BUILD)/audit
	iverilog -g2012 -s alu_vectors_tb -o $(BUILD)/alu-test src/rv32e_core.v test/alu_vectors_tb.sv
	vvp $(BUILD)/alu-test +vectors=$(BUILD)/audit

GF_MODELS = $(PDK_ROOT)/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu7t5v0/verilog
gate-test: $(BUILD)/selftest.hex
	iverilog -g2012 -DGL_TEST -DFUNCTIONAL -DUSE_POWER_PINS '-DUNIT_DELAY=#1' \
		-s soc_tb -o $(BUILD)/gate-test "$(GF_MODELS)/primitives.v" \
		"$(GF_MODELS)/gf180mcu_fd_sc_mcu7t5v0.v" "$(NETLIST)" test/soc_tb.sv
	vvp $(BUILD)/gate-test +image=$(BUILD)/selftest.hex +size=$$(wc -l < $(BUILD)/selftest.hex) $(SIM_ARGS)

$(BUILD):
	mkdir -p $@

$(BUILD)/selftest.elf: sdk/start.S sdk/selftest.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(FIRMWARE_CPPFLAGS) $(ARCH) $(FIRMWARE_OPT) -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld sdk/start.S sdk/selftest.c -o $@

$(BUILD)/%.hex: $(BUILD)/%.elf
	$(CROSS)objcopy -O binary $< $(basename $@).bin
	python3 -c "from pathlib import Path; data = Path('$(basename $@).bin').read_bytes(); print(''.join(f'{byte:02x}\\n' for byte in data), end='')" > $@
