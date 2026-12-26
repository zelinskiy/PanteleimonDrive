#ifndef PIN_H
#define PIN_H

#include <stdbool.h>
#include <stdint.h>

#include "stm32f1xx.h"

#define PIN_ANALOG_INPUT    0x0u
#define PIN_OUTPUT_2MHZ     0x2u
#define PIN_INPUT_FLOATING  0x4u
#define PIN_INPUT_PULL      0x8u
#define PIN_AF_PUSH_PULL_50 0xBu

typedef struct {
    GPIO_TypeDef *port;
    uint8_t pin;
    uint8_t mode;
    bool output_high;
} pin_setup_t;

static inline void pin_write(GPIO_TypeDef *port, uint32_t pin, bool level)
{
    port->BSRR = level ? (1u << pin) : (1u << (pin + 16u));
}

static inline bool pin_read(const GPIO_TypeDef *port, uint32_t pin)
{
    return (port->IDR & (1u << pin)) != 0u;
}

void pin_configure(const pin_setup_t *setup);
void pin_configure_all(const pin_setup_t *setups, uint32_t count);

#endif
