#include "board.h"

#include "gpio_map.h"

#define ADC_CALIBRATION_TIMEOUT_MS 10u
#define ADC_SETTLE_MS              1u

static const pin_setup_t pin_setups[] = {
    { LOCK_EN_PORT,  LOCK_EN_PIN,  PIN_OUTPUT_2MHZ,     !LOCK_EN_ACTIVE_HIGH  },
    { MOTOR_EN_PORT, MOTOR_EN_PIN, PIN_OUTPUT_2MHZ,     !MOTOR_EN_ACTIVE_HIGH },
    { PELT_EN_PORT,  PELT_EN_PIN,  PIN_OUTPUT_2MHZ,     !PELT_EN_ACTIVE_HIGH  },
    { LED_R_PORT,    LED_R_PIN,    PIN_OUTPUT_2MHZ,     !LED_R_ACTIVE_HIGH    },
    { LED_G_PORT,    LED_G_PIN,    PIN_OUTPUT_2MHZ,     !LED_G_ACTIVE_HIGH    },
    { LED_B_PORT,    LED_B_PIN,    PIN_OUTPUT_2MHZ,     !LED_B_ACTIVE_HIGH    },
    { LATCH_PORT,    LATCH_PIN,    PIN_INPUT_FLOATING,  false                 },
    { NTC_AIR_PORT,  NTC_AIR_PIN,  PIN_ANALOG_INPUT,    false                 },
    { NTC_COLD_PORT, NTC_COLD_PIN, PIN_ANALOG_INPUT,    false                 },
    { NTC_HOT_PORT,  NTC_HOT_PIN,  PIN_ANALOG_INPUT,    false                 },
    { CAN_RX_PORT,   CAN_RX_PIN,   PIN_INPUT_FLOATING,  false                 },
    { CAN_TX_PORT,   CAN_TX_PIN,   PIN_AF_PUSH_PULL_50, false                 },
};

static bool wait_until_clear(const volatile uint32_t *reg, uint32_t mask, uint32_t timeout_ms)
{
    const uint32_t start = board_ticks_ms();

    while ((*reg & mask) != 0u) {
        if (board_ticks_ms() - start > timeout_ms) {
            return false;
        }
    }
    return true;
}

static void adc_init(void)
{
    ADC1->SMPR2 = (7u << ADC_SMPR2_SMP0_Pos) | (7u << ADC_SMPR2_SMP1_Pos) | (7u << ADC_SMPR2_SMP2_Pos);
    ADC1->SQR1 = 0u;
    ADC1->CR2 = ADC_CR2_ADON;

    const uint32_t settle_start = board_ticks_ms();
    while (board_ticks_ms() - settle_start <= ADC_SETTLE_MS) {
    }

    ADC1->CR2 |= ADC_CR2_CAL;
    wait_until_clear(&ADC1->CR2, ADC_CR2_CAL, ADC_CALIBRATION_TIMEOUT_MS);

    ADC1->CR2 |= ADC_CR2_EXTSEL | ADC_CR2_EXTTRIG;
}

void board_init(void)
{
    RCC->APB2ENR |= RCC_APB2ENR_IOPAEN | RCC_APB2ENR_IOPBEN | RCC_APB2ENR_AFIOEN | RCC_APB2ENR_ADC1EN;
    RCC->APB1ENR |= RCC_APB1ENR_CAN1EN;

    pin_configure_all(pin_setups, sizeof(pin_setups) / sizeof(pin_setups[0]));

    tick_init();

    adc_init();
}
