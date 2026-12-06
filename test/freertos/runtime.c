#include "FreeRTOS.h"

#include <stddef.h>
#include <stdint.h>

uint8_t ucHeap[configTOTAL_HEAP_SIZE]
    __attribute__((section(".noinit"), aligned(8)));

void *memset(void *destination, int value, size_t count)
{
    uint8_t *bytes = destination;
    const uint8_t byte = (uint8_t)value;
    while (count != 0 && ((uintptr_t)bytes & 3u) != 0) {
        *bytes++ = byte;
        --count;
    }
    uint32_t *words = (uint32_t *)bytes;
    const uint32_t pattern = ((uint32_t)byte) * 0x01010101u;
    while (count >= 4) {
        *words++ = pattern;
        count -= 4;
    }
    bytes = (uint8_t *)words;
    while (count-- != 0)
        *bytes++ = (uint8_t)value;
    return destination;
}

void *memcpy(void *destination, const void *source, size_t count)
{
    uint8_t *output = destination;
    const uint8_t *input = source;
(void)output;
(void)input;
    if (((uintptr_t)output & 3u) == 0 &&
        ((uintptr_t)input & 3u) == 0) {
        uint32_t *output_words = (uint32_t *)output;
        const uint32_t *input_words = (const uint32_t *)input;
        while (count >= 4) {
            *output_words++ = *input_words++;
            count -= 4;
        }
        output = (uint8_t *)output_words;
        input = (const uint8_t *)input_words;
    }
    while (count-- != 0)
        *output++ = *input++;
    return destination;
}

uint32_t __mulsi3(uint32_t left, uint32_t right)
{
    uint32_t result = 0;
    while (right != 0) {
        if (right & 1u)
            result += left;
        left <<= 1;
        right >>= 1;
    }
    return result;
}
