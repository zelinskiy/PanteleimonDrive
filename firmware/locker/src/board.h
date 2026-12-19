#ifndef BOARD_H
#define BOARD_H

#include <stdbool.h>
#include <stdint.h>

#include "stm32f1xx.h"

#define SYSCLK_HZ 8000000u

void board_init(void);
uint32_t board_ticks_ms(void);
void board_wait_for_tick(void);

static inline void pin_write(GPIO_TypeDef *port, uint32_t pin, bool level)
{
    port->BSRR = level ? (1u << pin) : (1u << (pin + 16u));
}

static inline bool pin_read(const GPIO_TypeDef *port, uint32_t pin)
{
    return (port->IDR & (1u << pin)) != 0u;
}

#endif
