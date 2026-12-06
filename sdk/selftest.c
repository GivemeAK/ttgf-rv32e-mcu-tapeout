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
static int test_psram_store_lanes(void)
{
    static volatile union {
        uint32_t word;
        uint16_t half[2];
        uint8_t byte[4];
    } value;

    value.word = 0x44332211;
    value.byte[0] = 0xa0;
    if (value.word != 0x443322a0) return 0;
    value.byte[1] = 0xb1;
    if (value.word != 0x4433b1a0) return 0;
    value.byte[2] = 0xc2;
    if (value.word != 0x44c2b1a0) return 0;
    value.byte[3] = 0xd3;
    if (value.word != 0xd3c2b1a0) return 0;
    value.half[0] = 0x5678;
    if (value.word != 0xd3c25678) return 0;
    value.half[1] = 0xabcd;
    return value.word == 0xabcd5678;
}

static int test_peripherals(void)
{
    volatile uint32_t *rx = (void *)0x10000008;
    volatile uint32_t *rx_status = (void *)0x1000000c;
    volatile const uint32_t *cycles = (void *)0x10000020;

    uint32_t start = *cycles;
    while (!(*rx_status & 2)) {
    }
    for (uint32_t i = 0; i < 4; ++i)
        if (*rx != 0xa1 + i)
            return 0;
    if (*rx_status != 2)
        return 0;
    *rx_status = 2;
    return *rx_status == 0 && *cycles != start;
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
    if (!test_peripherals() || !test_psram_store_lanes()) {
        uart_write("RV32E SELFTEST FAIL\n");
        return 1;
    }
#endif
    uart_write("RV32E SELFTEST PASS\n");
    return 0;
}
