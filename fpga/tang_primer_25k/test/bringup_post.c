#include <stdint.h>


static volatile uint32_t initialized = 0x5aa5c33c;
static volatile uint32_t zero_initialized;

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
    if (initialized != 0x5aa5c33c || zero_initialized != 0) {
        uart_write("BOOT POST FAIL\n");
        return 1;
    }

    uart_write("BOOT POST PASS\n");
    return 0;
}
