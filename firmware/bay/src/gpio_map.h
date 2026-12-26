#ifndef GPIO_MAP_H
#define GPIO_MAP_H

#include "stm32f1xx.h"

/* Source: KiCad rover vehicle schematic (hardware/kicad/rover_vehicle.kicad_sch), body node U18.
 * The schematic gives net names only, the port and pin numbers are an assumption (TBD). */

#define HAT_LOCK_CMD_PORT        GPIOB
#define HAT_LOCK_CMD_PIN         0u
#define HAT_LOCK_CMD_ACTIVE_HIGH 1

#define HAT_SERVO_PORT        GPIOA
#define HAT_SERVO_PIN         8u
#define HAT_SERVO_ACTIVE_HIGH 1

#define HAT_CLOSED_IN_PORT         GPIOB
#define HAT_CLOSED_IN_PIN          5u
#define HAT_CLOSED_IN_CLOSED_LEVEL 0

#define CAN_RX_PORT GPIOA
#define CAN_RX_PIN  11u
#define CAN_TX_PORT GPIOA
#define CAN_TX_PIN  12u

#endif
