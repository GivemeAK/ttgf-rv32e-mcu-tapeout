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
    uart_write("RV32E SELFTEST PASS\n");
    return 0;
}
