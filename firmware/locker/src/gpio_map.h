#ifndef GPIO_MAP_H
#define GPIO_MAP_H

#include "stm32f1xx.h"

/* Source: KiCad A1 locker schematic rev B (hardware/kicad/rover_locker.kicad_sch), U3 pin map. */

#define LOCK_EN_PORT        GPIOB
#define LOCK_EN_PIN         0u
#define LOCK_EN_ACTIVE_HIGH 1

#define MOTOR_EN_PORT        GPIOB
#define MOTOR_EN_PIN         1u
#define MOTOR_EN_ACTIVE_HIGH 1

#define PELT_EN_PORT        GPIOA
#define PELT_EN_PIN         8u
#define PELT_EN_ACTIVE_HIGH 1

#define LED_R_PORT        GPIOB
#define LED_R_PIN         6u
#define LED_R_ACTIVE_HIGH 1

#define LED_G_PORT        GPIOB
#define LED_G_PIN         7u
#define LED_G_ACTIVE_HIGH 1

#define LED_B_PORT        GPIOB
#define LED_B_PIN         8u
#define LED_B_ACTIVE_HIGH 1

#define LATCH_PORT        GPIOB
#define LATCH_PIN         5u
#define LATCH_CLOSED_LEVEL 0

#define NTC_AIR_PORT      GPIOA
#define NTC_AIR_PIN       0u
#define NTC_AIR_ADC_CH    0u

#define NTC_COLD_PORT     GPIOA
#define NTC_COLD_PIN      1u
#define NTC_COLD_ADC_CH   1u

#define NTC_HOT_PORT      GPIOA
#define NTC_HOT_PIN       2u
#define NTC_HOT_ADC_CH    2u

#define CAN_RX_PORT       GPIOA
#define CAN_RX_PIN        11u
#define CAN_TX_PORT       GPIOA
#define CAN_TX_PIN        12u

#define NFC_IRQ_PORT      GPIOB
#define NFC_IRQ_PIN       10u
#define NFC_RST_PORT      GPIOB
#define NFC_RST_PIN       11u
#define NFC_NSS_PORT      GPIOB
#define NFC_NSS_PIN       12u
#define NFC_SCK_PORT      GPIOB
#define NFC_SCK_PIN       13u
#define NFC_MISO_PORT     GPIOB
#define NFC_MISO_PIN      14u
#define NFC_MOSI_PORT     GPIOB
#define NFC_MOSI_PIN      15u

#endif
