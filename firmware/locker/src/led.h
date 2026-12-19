#ifndef LED_H
#define LED_H

#include <stdbool.h>

typedef struct {
    bool red;
    bool green;
    bool blue;
} led_color_t;

void led_set(led_color_t color);

#endif
