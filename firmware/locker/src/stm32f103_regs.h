#ifndef STM32F103_REGS_H
#define STM32F103_REGS_H

#include <stdint.h>

#define REG32(addr) (*(volatile uint32_t *)(addr))

#define RCC_APB2ENR     REG32(0x40021018u)
#define RCC_APB2ENR_IOPCEN (1u << 4)

#define GPIOC_CRH       REG32(0x40011004u)
#define GPIOC_BSRR      REG32(0x40011010u)

#define SYSTICK_CTRL    REG32(0xE000E010u)
#define SYSTICK_LOAD    REG32(0xE000E014u)
#define SYSTICK_VAL     REG32(0xE000E018u)
#define SYSTICK_CTRL_ENABLE    (1u << 0)
#define SYSTICK_CTRL_CLKSOURCE (1u << 2)
#define SYSTICK_CTRL_COUNTFLAG (1u << 16)

#endif
