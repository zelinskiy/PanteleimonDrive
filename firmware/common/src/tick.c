#include "tick.h"

#include "stm32f1xx.h"

static volatile uint32_t tick_count_ms;

void SysTick_Handler(void)
{
    tick_count_ms++;
}

void tick_init(void)
{
    SysTick_Config(SYSCLK_HZ / 1000u);
}

uint32_t board_ticks_ms(void)
{
    return tick_count_ms;
}

void board_wait_for_tick(void)
{
    const uint32_t start = tick_count_ms;

    while (tick_count_ms == start) {
        __WFI();
    }
}
