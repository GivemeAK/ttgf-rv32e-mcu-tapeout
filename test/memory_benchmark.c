#include <stdint.h>

#define BENCHMARK_WORDS 64u
#define PERF_COUNTER (*(volatile const uint32_t *)0x10000020u)
#define BENCHMARK_RESULT (*(volatile uint32_t *)0x01000700u)
#define BENCHMARK_FAILED 0xdead0001u

int main(void)
{
    volatile uint32_t *const memory = (void *)0x01000800u;
    const uint32_t start = PERF_COUNTER;

    for (uint32_t index = 0; index < BENCHMARK_WORDS; ++index)
        memory[index] = index ^ 0xa5a55a5au;

    const uint32_t elapsed = PERF_COUNTER - start;
    for (uint32_t index = 0; index < BENCHMARK_WORDS; ++index)
        if (memory[index] != (index ^ 0xa5a55a5au)) {
            BENCHMARK_RESULT = BENCHMARK_FAILED;
            return 1;
        }

    BENCHMARK_RESULT = elapsed;
    return elapsed == 0;
}
