#include <stdint.h>

#define MMIO(address) (*(volatile uint32_t *)(address))
#define GPIO MMIO(0x10000010u)
#define RX MMIO(0x10000008u)
#define RX_STATUS MMIO(0x1000000cu)
#define CYCLES MMIO(0x10000020u)

static volatile uint32_t interrupt_count;
static volatile uint32_t received_data;
static volatile uint32_t failed;

uint32_t *irq_dispatch(uint32_t *frame, uint32_t cause)
{
    if ((frame[1] & 0x88) != 0x80 || cause != 0x8000000bu) {
        failed = 10;
        return frame;
    }
    if (!(RX_STATUS & 1)) {
        failed = 11;
        return frame;
    }
    received_data = RX & 0xff;
    ++interrupt_count;
    return frame;
}

static void uart_write(const char *message)
{
    volatile uint8_t *const tx = (void *)0x10000000u;
    volatile const uint32_t *const status = (void *)0x10000004u;
    while (*message) {
        while (!(*status & 1)) {
        }
        *tx = (uint8_t)*message++;
    }
    while (!(*status & 1)) {
    }
}

int main(void)
{
    __asm__ volatile ("csrw mtvec, %0" :: "r"(16u) : "memory");

    GPIO = 1;
    while (!(RX_STATUS & 2)) {
    }
    // Let the transmitter finish the final byte before inspecting the FIFO.
    const uint32_t burst_done = CYCLES + 2000u;
    while ((int32_t)(CYCLES - burst_done) < 0) {
    }
    if ((RX_STATUS & 3) != 3) {
        failed = 20;
    }
    uint32_t expected = 0x11;
    for (uint32_t index = 0; index < 4; ++index, expected += 0x11) {
        if (!(RX_STATUS & 1) || RX != expected) {
            if (!failed)
                failed = 30 + index;
        }
    }
    RX_STATUS = 2;
    if (RX_STATUS != 0) {
        failed = 40;
    }

    // Enable only the UART source before the testbench starts the next frame.
    __asm__ volatile ("csrw mie, %0" :: "r"(0x800u) : "memory");
    GPIO = 2;
    __asm__ volatile ("csrs mstatus, %0" :: "r"(0x8u) : "memory");
    while (interrupt_count == 0) {
    }
    __asm__ volatile ("csrc mstatus, %0" :: "r"(0x8u) : "memory");

    const int passed =
        !failed &&
        interrupt_count == 1 &&
        received_data == 0xa5;
    if (!passed && !failed)
        failed = 50;
    uart_write(passed ? "UART STRESS PASS\n" : "UART STRESS FAIL\n");
    return passed ? 0 : 1;
}
