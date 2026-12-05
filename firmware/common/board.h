#ifndef BOARD_H
#define BOARD_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* PB0 and PB1 stand for the two MOSFET gates. */
#define PIN_LIGHTS 0
#define PIN_LOCK   1

void board_init(void);

void link_init(void);                      /* USART2: TELEM2 */
void link_write(const uint8_t *data, size_t len);
size_t link_read(uint8_t *data, size_t cap);

void console_init(void);                   /* USART3: debug console */
void console_line(const char *text);
int console_getc(void);                    /* blocks */

void pin_write(int pin, bool on);
uint32_t now_ms(void);

#endif
