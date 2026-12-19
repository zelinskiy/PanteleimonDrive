#ifndef TICK_H
#define TICK_H

#include <stdint.h>

#define SYSCLK_HZ 8000000u

void tick_init(void);
uint32_t board_ticks_ms(void);
void board_wait_for_tick(void);

#endif
