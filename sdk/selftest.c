#include <stdint.h>


static volatile uint32_t initialized = 0x12345678;
static volatile uint32_t zero_initialized;
static volatile uint8_t scratch[4];

static void uart_write(const char *message)
{
    volatile uint8_t *const tx = (void *)0x10000000;
    volatile const uint32_t *const status = (void *)0x10000004;
    while (*message) {
        while (!(*status & 1)) {
        }
        *tx = (uint8_t)*message++;
    }
    while (!(*status & 1)) {
    }
}

#ifdef PERIPHERAL_SELFTEST
static int test_peripherals(void)
{
    volatile uint32_t *rx = (void *)0x10000008;
    volatile uint32_t *rx_status = (void *)0x1000000c;
    volatile uint32_t *cycles = (void *)0x10000020;
    volatile uint32_t *deadline = (void *)0x10000028;
    volatile uint32_t *timer = (void *)0x1000002c;

    while (!(*rx_status & 2)) {
    }
    for (uint32_t i = 0; i < 4; ++i)
        if (*rx != 0xa1 + i)
            return 0;
    if (*rx_status != 2)
        return 0;
    *rx_status = 2;
    if (*rx_status != 0)
        return 0;

    uint32_t start = *cycles;
    *deadline = start + 16000;
    if (*timer != 2)
        return 0;
    while (!(*timer & 1)) {
    }
    if (*timer != 1 || *cycles - start < 16000)
        return 0;
    *timer = 1;
    return *timer == 0;
}
#endif

int main(void)
{
    volatile uint32_t stack_word = initialized;
    scratch[1] = 0xa5;
    scratch[2] = 0x5a;
    if (stack_word != 0x12345678 || zero_initialized != 0 ||
        scratch[0] != 0 || scratch[1] != 0xa5 ||
        scratch[2] != 0x5a || scratch[3] != 0) {
        uart_write("RV32E SELFTEST FAIL\n");
        return 1;
    }
#ifdef PERIPHERAL_SELFTEST
    if (!test_peripherals()) {
        uart_write("RV32E SELFTEST FAIL\n");
        return 1;
    }
#endif
    uart_write("RV32E SELFTEST PASS\n");
    return 0;
}
