ENTRY(_start)
MEMORY {
    FLASH (rx) : ORIGIN = 0, LENGTH = 64K
    RAM (rw) : ORIGIN = 0x01000000, LENGTH = 64K
}
SECTIONS {
    .text : {
        KEEP(*(.text.vectors))
        KEEP(*(.text.start))
        *(.text .text.*)
        *(.text.bootfault)
    } > FLASH
    .rodata : {
        *(.rodata .rodata.* .srodata .srodata.*)
        . = ALIGN(4);
    } > FLASH
    .data : {
        . = ALIGN(4);
        __data_start = .;
        *(.data .data.* .sdata .sdata.*)
        . = ALIGN(4);
        __data_end = .;
    } > RAM AT> FLASH
    __data_load = LOADADDR(.data);
    ASSERT((__data_load & 3) == 0, "Flash data image must be word aligned")
    .bss (NOLOAD) : {
        . = ALIGN(4);
        __bss_start = .;
        *(.bss .bss.* .sbss .sbss.* COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > RAM
    .noinit (NOLOAD) : {
        . = ALIGN(8);
        __noinit_start = .;
        KEEP(*(.noinit .noinit.*))
        . = ALIGN(8);
        __noinit_end = .;
    } > RAM
    __stack_top = ORIGIN(RAM) + LENGTH(RAM);
    ASSERT(__noinit_end <= __stack_top - 4096, "Firmware leaves less than 4 KiB for stack")
}
