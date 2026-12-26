#include "motor.h"

#include "board.h"
#include "gpio_map.h"

void motor_set(bool on)
{
    pin_write(MOTOR_EN_PORT, MOTOR_EN_PIN, on == MOTOR_EN_ACTIVE_HIGH);
}
