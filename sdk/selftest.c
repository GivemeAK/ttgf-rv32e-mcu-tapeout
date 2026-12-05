#include <stdint.h>

#ifdef FETCH_BUFFER_TEST
extern unsigned test_fetch_invalidation(unsigned replacement);
asm(
    ".pushsection .text.fetch_test, \"ax\"\n"
    ".balign 32\n"
    ".global test_fetch_invalidation\n"
    "test_fetch_invalidation:\n"
    "mv a1, a0\n"
    "auipc a2, 0\n"
    "jal t0, 1f\n"
    "sw a1, 20(a2)\n"
    "jal t0, 1f\n"
    "ret\n"
    "1: addi a0, zero, 1\n"
    "jr t0\n"
    ".popsection\n"
);
#endif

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
#ifdef FETCH_BUFFER_TEST
    volatile const uint32_t *const transactions = (void *)0x10000024;
    uint32_t before = *transactions;
    // Replace the cached ADDI with ADDI a0, zero, 2 and fetch it again.
    if (test_fetch_invalidation(0x00200513) != 2 || *transactions <= before) {
        uart_write("RV32E SELFTEST FAIL\n");
        return 1;
    }
#endif
    uart_write("RV32E SELFTEST PASS\n");
    return 0;
}
