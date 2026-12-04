CROSS ?= riscv64-unknown-elf-
BUILD ?= build
ARCH = -march=rv32e -mabi=ilp32e
RTL = src/rv32e_core.v src/spi_ram.v src/rv32e_mcu.v src/uart_tx.sv

.PHONY: test core-test
test: core-test $(BUILD)/selftest.hex
	iverilog -g2012 -s soc_tb -o $(BUILD)/soc-test $(RTL) test/soc_tb.sv
	vvp $(BUILD)/soc-test +image=$(BUILD)/selftest.hex +size=$$(wc -l < $(BUILD)/selftest.hex)

core-test: | $(BUILD)
	iverilog -g2012 -s core_tb -o $(BUILD)/core-test src/rv32e_core.v test/core_tb.sv
	vvp $(BUILD)/core-test

$(BUILD):
	mkdir -p $@

$(BUILD)/selftest.elf: sdk/start.S sdk/selftest.c sdk/memory.ld | $(BUILD)
	$(CROSS)gcc $(ARCH) -Os -Wall -Wextra -ffreestanding -fno-pic -msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,sdk/memory.ld sdk/start.S sdk/selftest.c -o $@

$(BUILD)/selftest.hex: $(BUILD)/selftest.elf
	$(CROSS)objcopy -O binary $< $(BUILD)/selftest.bin
	python3 -c "from pathlib import Path; data = Path('$(BUILD)/selftest.bin').read_bytes(); print(''.join(f'{byte:02x}\\n' for byte in data), end='')" > $@
