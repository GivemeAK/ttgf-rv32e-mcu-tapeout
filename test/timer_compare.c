#include <stdint.h>

#define MMIO(address) (*(volatile uint32_t *)(address))
#define CYCLES MMIO(0x10000020u)
#define TIMER_ACK MMIO(0x10000028u)
#define TIMER_COMPARE MMIO(0x1000002cu)
#define TIMER_STATUS MMIO(0x10000030u)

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
    TIMER_STATUS = 0;
    TIMER_ACK = 1;
    TIMER_COMPARE = 0x4000u;
    if (TIMER_COMPARE != 0x4000u)
        goto fail;

    TIMER_STATUS = 1;
    if (!(TIMER_STATUS & 1))
        goto fail;

    const uint32_t timeout = CYCLES + 50000u;
    while (!(TIMER_STATUS & 2) && (int32_t)(CYCLES - timeout) < 0) {
    }
    if (!(TIMER_STATUS & 2))
        goto fail;
    if (TIMER_STATUS & 1)
        goto fail;

    TIMER_ACK = 1;
    const uint32_t settle = CYCLES + 200u;
    while ((int32_t)(CYCLES - settle) < 0) {
    }
    if (TIMER_STATUS & 2)
        goto fail;

    uart_write("TIMER COMPARE PASS\n");
    return 0;

fail:
    uart_write("TIMER COMPARE FAIL\n");
    return 1;
}
