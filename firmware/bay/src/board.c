#include "board.h"

#include "gpio_map.h"

static const pin_setup_t pin_setups[] = {
    { HAT_LOCK_CMD_PORT,  HAT_LOCK_CMD_PIN,  PIN_OUTPUT_2MHZ,     !HAT_LOCK_CMD_ACTIVE_HIGH },
    { HAT_SERVO_PORT,     HAT_SERVO_PIN,     PIN_OUTPUT_2MHZ,     !HAT_SERVO_ACTIVE_HIGH    },
    { HAT_CLOSED_IN_PORT, HAT_CLOSED_IN_PIN, PIN_INPUT_PULL,      true                      },
    { CAN_RX_PORT,        CAN_RX_PIN,        PIN_INPUT_FLOATING,  false                     },
    { CAN_TX_PORT,        CAN_TX_PIN,        PIN_AF_PUSH_PULL_50, false                     },
};

void board_init(void)
{
    RCC->APB2ENR |= RCC_APB2ENR_IOPAEN | RCC_APB2ENR_IOPBEN | RCC_APB2ENR_AFIOEN;
    RCC->APB1ENR |= RCC_APB1ENR_CAN1EN;

    pin_configure_all(pin_setups, sizeof(pin_setups) / sizeof(pin_setups[0]));

    tick_init();
}
