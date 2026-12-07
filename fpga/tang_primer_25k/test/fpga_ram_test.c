#include <stdint.h>

#define RAM_BASE 0x01000000u
#define TEST_BYTES 0x00002000u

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
    volatile uint32_t *const words = (void *)RAM_BASE;
    volatile uint16_t *const halves = (void *)RAM_BASE;
    volatile uint8_t *const bytes = (void *)RAM_BASE;

    for (uint32_t offset = 0; offset < TEST_BYTES; offset += 4) {
        words[offset / 4] = 0xa5c30000u ^ offset;
    }
    for (uint32_t offset = 0; offset < TEST_BYTES; offset += 4) {
        if (words[offset / 4] != (0xa5c30000u ^ offset))
            goto fail;
    }

    for (uint32_t offset = 0; offset < 2048; offset += 2) {
        halves[offset / 2] = (uint16_t)(offset ^ 0x5aa5u);
    }
    for (uint32_t offset = 0; offset < 2048; offset += 2) {
        if (halves[offset / 2] != (uint16_t)(offset ^ 0x5aa5u))
            goto fail;
    }

    for (uint32_t offset = 0; offset < 4096; ++offset) {
        bytes[offset] = (uint8_t)(offset ^ 0x3cu);
    }
    for (uint32_t offset = 0; offset < 4096; ++offset) {
        if (bytes[offset] != (uint8_t)(offset ^ 0x3cu))
            goto fail;
    }

    uart_write("FPGA RAM TEST PASS\n");
    return 0;

fail:
    uart_write("FPGA RAM TEST FAIL\n");
    return 1;
}
