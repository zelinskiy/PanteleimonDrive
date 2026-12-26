#include "peltier.h"

#include "board.h"
#include "gpio_map.h"

void peltier_set(bool on)
{
    pin_write(PELT_EN_PORT, PELT_EN_PIN, on == PELT_EN_ACTIVE_HIGH);
}
