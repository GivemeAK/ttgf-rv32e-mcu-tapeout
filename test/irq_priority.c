#include <stdint.h>

#define MMIO(address) (*(volatile uint32_t *)(address))
#define GPIO MMIO(0x10000010u)
#define RX MMIO(0x10000008u)
#define RX_STATUS MMIO(0x1000000cu)
#define TICK_ACK MMIO(0x10000028u)

#define CAUSE_UART 0x8000000bu
#define CAUSE_TIMER 0x80000007u

static volatile uint32_t causes[2];
static volatile uint32_t event_count;
static volatile uint32_t failed;

static inline uint32_t read_mip(void)
{
    uint32_t value;
    __asm__ volatile ("csrr %0, mip" : "=r"(value));
    return value;
}

static inline void write_mie(uint32_t value)
{
    __asm__ volatile ("csrw mie, %0" :: "r"(value) : "memory");
}

static inline void set_mstatus(uint32_t value)
{
    __asm__ volatile ("csrs mstatus, %0" :: "r"(value) : "memory");
}

static inline void clear_mstatus(uint32_t value)
{
    __asm__ volatile ("csrc mstatus, %0" :: "r"(value) : "memory");
}

uint32_t *irq_dispatch(uint32_t *frame, uint32_t cause)
{
    if ((frame[1] & 0x88) != 0x80) {
        failed = 1;
        return frame;
    }

    if (event_count < 2)
        causes[event_count] = cause;
    ++event_count;

    if (cause == CAUSE_UART) {
        if (!(RX_STATUS & 1) || RX != 0x5a)
            failed = 1;
    } else if (cause == CAUSE_TIMER) {
        TICK_ACK = 1;
    } else {
        failed = 1;
    }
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
    while (!(read_mip() & 0x80)) {
    }

    // Tell the testbench to deliver UART while the timer is already pending.
    GPIO = 2;
    while (!(RX_STATUS & 1)) {
    }

    write_mie(0x880);
    set_mstatus(0x8);
    while (event_count < 2) {
    }
    clear_mstatus(0x8);

    const int passed =
        !failed &&
        event_count == 2 &&
        causes[0] == CAUSE_UART &&
        causes[1] == CAUSE_TIMER;
    uart_write(passed ? "IRQ PRIORITY PASS\n" : "IRQ PRIORITY FAIL\n");
    return passed ? 0 : 1;
}
