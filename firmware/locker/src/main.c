#include <stdint.h>

#include "gpio_map.h"
#include "stm32f103_regs.h"

/* TBD: HSI 8 MHz without PLL is assumed */
#define SYSCLK_HZ           8000000u
#define LED_HALF_PERIOD_MS  500u

static void systick_init(void)
{
    SYSTICK_LOAD = SYSCLK_HZ / 1000u - 1u;
    SYSTICK_VAL = 0u;
    SYSTICK_CTRL = SYSTICK_CTRL_CLKSOURCE | SYSTICK_CTRL_ENABLE;
}

static void delay_ms(uint32_t ms)
{
    while (ms--) {
        while (!(SYSTICK_CTRL & SYSTICK_CTRL_COUNTFLAG)) {
        }
    }
}

static void led_init(void)
{
    const uint32_t shift = (LED_PIN_NUMBER - 8u) * 4u;

    RCC_APB2ENR |= RCC_APB2ENR_IOPCEN;
    GPIOC_CRH = (GPIOC_CRH & ~(0xFu << shift)) | (0x2u << shift);
}

static void led_set(int on)
{
    const int level = LED_ACTIVE_LOW ? !on : on;

    if (level) {
        GPIOC_BSRR = 1u << LED_PIN_NUMBER;
    } else {
        GPIOC_BSRR = 1u << (LED_PIN_NUMBER + 16u);
    }
}

int main(void)
{
    systick_init();
    led_init();

    for (;;) {
        led_set(1);
        delay_ms(LED_HALF_PERIOD_MS);
        led_set(0);
        delay_ms(LED_HALF_PERIOD_MS);
    }
}
