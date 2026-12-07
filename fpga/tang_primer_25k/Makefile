CROSS ?= riscv64-unknown-elf-
ARCH = -march=rv32e -mabi=ilp32e
IRQ_ARCH = $(shell $(CROSS)gcc -march=rv32e_zicsr -mabi=ilp32e -x c \
	-c /dev/null -o /dev/null >/dev/null 2>&1 && \
	echo "-march=rv32e_zicsr -mabi=ilp32e" || \
	echo "-march=rv32e -mabi=ilp32e")
BUILD ?= build
FIRMWARE_CPPFLAGS ?=
RTL = ../../src/rv32e_core.v ../../src/debug_uart_packet.v \
	../../src/qspi_memory.v ../../src/rv32e_mcu.v ../../src/uart_tx.sv \
	src/uart_rx_fpga.v src/qspi_slave_model.v src/rv32e_fpga_soc.v \
	src/boot_rom.v src/tang_primer_25k_top.v

.PHONY: all firmware firmware-selftest firmware-post firmware-irq firmware-ram \
	simulate simulate-post simulate-irq simulate-ram simulate-faults clean
all: firmware

firmware: firmware-selftest

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/selftest.elf: ../../sdk/start.S ../../sdk/selftest.c fpga.ld | $(BUILD)
	$(CROSS)gcc $(FIRMWARE_CPPFLAGS) $(ARCH) -Os -Wall -Wextra -ffreestanding -fno-pic \
		-msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,fpga.ld \
		../../sdk/start.S ../../sdk/selftest.c -o $@

$(BUILD)/selftest.bin: $(BUILD)/selftest.elf
	$(CROSS)objcopy -O binary $< $@

firmware-selftest: $(BUILD)/selftest.bin
	python3 generate_rom.py $(BUILD)/selftest.bin src/boot_rom.v

$(BUILD)/bringup-post.elf: ../../sdk/start.S test/bringup_post.c fpga.ld | $(BUILD)
	$(CROSS)gcc -DEARLY_POST $(ARCH) -Os -Wall -Wextra -ffreestanding -fno-pic \
		-msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,fpga.ld \
		../../sdk/start.S test/bringup_post.c -o $@

$(BUILD)/bringup-post.bin: $(BUILD)/bringup-post.elf
	$(CROSS)objcopy -O binary $< $@

firmware-post: $(BUILD)/bringup-post.bin
	python3 generate_rom.py $(BUILD)/bringup-post.bin src/boot_rom.v

firmware-irq: $(BUILD)/irq-test.bin
	python3 generate_rom.py $(BUILD)/irq-test.bin src/boot_rom.v

firmware-ram: $(BUILD)/fpga-ram-test.bin
	python3 generate_rom.py $(BUILD)/fpga-ram-test.bin src/boot_rom.v

$(BUILD)/irq-test.elf: ../../sdk/start.S ../../test/irq_vectors.S \
		../../test/irq_tasks.c fpga.ld | $(BUILD)
	$(CROSS)gcc $(IRQ_ARCH) -Os -Wall -Wextra -ffreestanding -fno-pic \
		-msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,fpga.ld \
		../../sdk/start.S ../../test/irq_vectors.S ../../test/irq_tasks.c -o $@

$(BUILD)/irq-test.bin: $(BUILD)/irq-test.elf
	$(CROSS)objcopy -O binary $< $@

$(BUILD)/fpga-ram-test.elf: ../../sdk/start.S test/fpga_ram_test.c fpga.ld | $(BUILD)
	$(CROSS)gcc $(ARCH) -Os -Wall -Wextra -ffreestanding -fno-pic \
		-msmall-data-limit=0 -nostdlib -Wl,--no-relax,-T,fpga.ld \
		../../sdk/start.S test/fpga_ram_test.c -o $@

$(BUILD)/fpga-ram-test.bin: $(BUILD)/fpga-ram-test.elf
	$(CROSS)objcopy -O binary $< $@

simulate:
	$(MAKE) firmware-selftest
	iverilog -g2012 -DSIMULATION -s fpga_soc_tb -o $(BUILD)/fpga-soc-test \
		$(RTL) tb/fpga_soc_tb.sv
	vvp $(BUILD)/fpga-soc-test

simulate-post:
	$(MAKE) firmware-post
	iverilog -g2012 -DSIMULATION -s fpga_soc_tb -o $(BUILD)/fpga-soc-post-test \
		$(RTL) tb/fpga_soc_tb.sv
	vvp $(BUILD)/fpga-soc-post-test +post

simulate-irq:
	$(MAKE) firmware-irq
	iverilog -g2012 -DSIMULATION -s fpga_soc_tb -o $(BUILD)/fpga-soc-irq-test \
		$(RTL) tb/fpga_soc_tb.sv
	vvp $(BUILD)/fpga-soc-irq-test +irq

simulate-ram:
	$(MAKE) firmware-ram
	iverilog -g2012 -DSIMULATION -s fpga_soc_tb -o $(BUILD)/fpga-soc-ram-test \
		$(RTL) tb/fpga_soc_tb.sv
	vvp $(BUILD)/fpga-soc-ram-test +ram

simulate-faults:
	$(MAKE) firmware-selftest
	iverilog -g2012 -DSIMULATION -s qspi_fault_tb -o $(BUILD)/qspi-fault-test \
		$(RTL) tb/qspi_fault_tb.sv
	vvp $(BUILD)/qspi-fault-test +flash-blank
	vvp $(BUILD)/qspi-fault-test +ram-stuck

clean:
	rm -rf $(BUILD)
