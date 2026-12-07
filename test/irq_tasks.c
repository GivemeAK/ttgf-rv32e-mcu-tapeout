#include <stdint.h>

#define MMIO(addr) (*(volatile uint32_t *)(addr))
#define GPIO MMIO(0x10000010)
#define RX MMIO(0x10000008)
#define RX_STATUS MMIO(0x1000000c)
#define CYCLES MMIO(0x10000020)
#define TICK_ACK MMIO(0x10000028)
#define TIMER_COMPARE MMIO(0x1000002c)
#define TIMER_STATUS MMIO(0x10000030)

static uint32_t high_stack[160] __attribute__((aligned(16)));
static uint32_t *low_frame, *high_frame;
static volatile uint32_t ticks, yields, received, low_progress, high_runs;
static volatile uint32_t failed;

static void high_task(void)
{
    uint32_t last_progress = 0;
    for (;;) {
        if (low_progress == last_progress) failed = 1;
        last_progress = low_progress;
        ++high_runs;
        __asm__ volatile ("ecall" ::: "memory");
    }
}

uint32_t *irq_dispatch(uint32_t *frame, uint32_t cause)
{
    if ((frame[1] & 0x88) != 0x80) failed = 1;
    switch (cause) {
    case 0x8000000b:
        if (!(RX_STATUS & 1) || RX != 0x5a) failed = 1;
        ++received;
        return frame;
    case 0x80000007:
        TICK_ACK = 1;
        ++ticks;
        if (ticks < 3) {
            TIMER_COMPARE = (uint16_t)(CYCLES + 20u);
            TIMER_STATUS = 1;
        }
        low_frame = frame;
        return high_frame;
    case 11:
        ++yields;
        frame[0] += 4;
        high_frame = frame;
        return low_frame;
    default:
        __asm__ volatile ("ebreak");
        return frame;
    }
}

int main(void)
{
    high_frame = high_stack + 160 - 16;
    high_frame[0] = (uintptr_t) high_task;
    high_frame[1] = 0x80;
    __asm__ volatile ("csrw mtvec, %0" :: "r"(16));
    GPIO = 1;
    while (!(RX_STATUS & 1)) {}
    if (received) failed = 1;
    TICK_ACK = 1;
    TIMER_COMPARE = (uint16_t)(CYCLES + 20u);
    TIMER_STATUS = 1;
    __asm__ volatile ("csrw mie, %0" :: "r"(0x880) : "memory");
    __asm__ volatile ("csrs mstatus, %0" :: "r"(8) : "memory");
    uint32_t local_progress = 0;
    while (high_runs < 3) {
        ++low_progress;
        if (low_progress != ++local_progress) failed = 1;
    }
    __asm__ volatile ("csrc mstatus, %0" :: "r"(8) : "memory");
    const char *message = (!failed && received == 1 && ticks == 3 && yields == 3)
        ? "RV32E SELFTEST PASS\n" : "RV32E SELFTEST FAIL\n";
    while (*message) {
        while (!(MMIO(0x10000004) & 1)) {}
        *(volatile uint8_t *)0x10000000 = *message++;
    }
    while (!(MMIO(0x10000004) & 1)) {}
    return 0;
}
