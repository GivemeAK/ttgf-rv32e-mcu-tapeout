#include <stdint.h>

int main(void)
{
    volatile uint32_t *const scratch = (void *)0x01000000u;
    *scratch = 0x13579bdfu;
    __asm__ volatile ("ebreak" ::: "memory");
    return 0;
}
