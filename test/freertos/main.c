#include "FreeRTOS.h"
#include "queue.h"
#include "task.h"

#include <stdint.h>

#define MMIO(address) (*(volatile uint32_t *)(address))
#define GPIO MMIO(0x10000010u)
#define TICK_ACK MMIO(0x10000028u)

#define WORK_ITEMS 8u
#define STACK_WORDS 128u

typedef struct {
    uint32_t sequence;
    uint32_t checksum;
} work_item_t;

static QueueHandle_t work_queue;
static TaskHandle_t producer_handle;
static TaskHandle_t consumer_handle;
static volatile uint32_t producer_done;
static volatile uint32_t consumer_done;
static volatile uint32_t sent_count;
static volatile uint32_t received_count;
static volatile uint32_t queue_errors;
static volatile uint32_t idle_count;
static volatile uint32_t failed;
static volatile uint32_t tick_observed;
static volatile uint32_t completion_mask;

static uint32_t checksum_for(uint32_t value)
{
    value ^= value << 13;
    value ^= value >> 17;
    value ^= value << 5;
    return value ^ 0xa5a55a5au;
}

void vPortSetupTimerInterrupt(void)
{
    __asm__ volatile ("csrw mtvec, %0" :: "r"(16u) : "memory");
    __asm__ volatile ("csrw mie, %0" :: "r"(0x80u) : "memory");
    TICK_ACK = 1;
}

void freertos_risc_v_application_interrupt_handler(void)
{
    uint32_t cause;
    __asm__ volatile ("csrr %0, mcause" : "=r"(cause));
    if (cause == 0x80000007u) {
        TICK_ACK = 1;
        tick_observed = 1;
        if (xTaskIncrementTick() != pdFALSE)
            vTaskSwitchContext();
    } else {
        failed = 1;
        for (;;) {
        }
    }
}

static void mark_complete(uint32_t bit)
{
    taskENTER_CRITICAL();
    completion_mask |= bit;
    GPIO = completion_mask |
           (failed ? 0x4u : 0u) |
           (tick_observed ? 0x8u : 0u);
    taskEXIT_CRITICAL();
}

static void producer(void *argument)
{
    (void)argument;
    work_item_t item = {0, 0};
    for (uint32_t sequence = 1; sequence <= WORK_ITEMS; ++sequence) {
        item.sequence = sequence;
        item.checksum = checksum_for(sequence);
        if (xQueueSend(work_queue, &item, portMAX_DELAY) != pdPASS) {
            queue_errors = queue_errors + 1;
            failed = 1;
            break;
        }
        sent_count = sequence;
        taskYIELD();
    }
    producer_done = 1;
    mark_complete(0x1u);
    for (;;)
        vTaskDelay(portMAX_DELAY);
}

static void consumer(void *argument)
{
    (void)argument;
    work_item_t item;
    uint32_t previous = 0;
    for (;;) {
        if (xQueueReceive(work_queue, &item, portMAX_DELAY) != pdPASS) {
            failed = 1;
            break;
        }
        if (item.sequence != previous + 1 ||
            item.sequence > WORK_ITEMS ||
            item.checksum != checksum_for(item.sequence)) {
            queue_errors = queue_errors + 1;
            failed = 1;
        }
        previous = item.sequence;
        received_count = received_count + 1;
        if (received_count == WORK_ITEMS)
            break;
    }
    consumer_done = 1;
    if (sent_count != WORK_ITEMS ||
        received_count != WORK_ITEMS ||
        queue_errors != 0)
        failed = 1;
    mark_complete(0x2u);
    for (;;)
        vTaskDelay(portMAX_DELAY);
}

void vApplicationIdleHook(void)
{
    idle_count = idle_count + 1;
}

void vApplicationStackOverflowHook(TaskHandle_t task, char *task_name)
{
    (void)task;
    (void)task_name;
    failed = 1;
    for (;;) {
    }
}

void vApplicationMallocFailedHook(void)
{
    failed = 1;
    for (;;) {
    }
}

int main(void)
{
    work_queue = xQueueCreate(8, sizeof(work_item_t));
    if (work_queue == NULL)
        failed = 1;

    if (xTaskCreate(
            producer,
            "producer",
            STACK_WORDS,
            NULL,
            1,
            &producer_handle) != pdPASS)
        failed = 1;
    if (xTaskCreate(
            consumer,
            "consumer",
            STACK_WORDS,
            NULL,
            1,
            &consumer_handle) != pdPASS)
        failed = 1;
    if (failed)
        for (;;) {
        }

    vTaskStartScheduler();
    for (;;) {
    }
}
