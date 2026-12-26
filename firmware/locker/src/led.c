#include "led.h"

#include "board.h"
#include "gpio_map.h"

static bool level_for(bool on, bool active_high)
{
    return on == active_high;
}

void led_set(led_color_t color)
{
    pin_write(LED_R_PORT, LED_R_PIN, level_for(color.red, LED_R_ACTIVE_HIGH));
    pin_write(LED_G_PORT, LED_G_PIN, level_for(color.green, LED_G_ACTIVE_HIGH));
    pin_write(LED_B_PORT, LED_B_PIN, level_for(color.blue, LED_B_ACTIVE_HIGH));
}
