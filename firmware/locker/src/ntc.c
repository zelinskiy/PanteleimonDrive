#include "ntc.h"

#include "board.h"
#include "gpio_map.h"

#define NTC_SAMPLES        8u
#define NTC_CONVERSION_TIMEOUT_MS 2u

volatile uint16_t ntc_raw[NTC_CHANNEL_COUNT];

static const uint8_t adc_channels[] = {
    [NTC_AIR]  = NTC_AIR_ADC_CH,
    [NTC_COLD] = NTC_COLD_ADC_CH,
    [NTC_HOT]  = NTC_HOT_ADC_CH,
};

static bool convert_once(uint8_t adc_channel, uint16_t *value)
{
    ADC1->SQR3 = adc_channel;
    ADC1->CR2 |= ADC_CR2_SWSTART;

    const uint32_t start = board_ticks_ms();
    while ((ADC1->SR & ADC_SR_EOS) == 0u) {
        if (board_ticks_ms() - start > NTC_CONVERSION_TIMEOUT_MS) {
            return false;
        }
    }

    *value = (uint16_t)ADC1->DR;
    return true;
}

bool ntc_read_raw(ntc_channel_t channel, uint16_t *raw)
{
    uint32_t sum = 0u;

    for (uint32_t i = 0u; i < NTC_SAMPLES; i++) {
        uint16_t sample;

        if (!convert_once(adc_channels[channel], &sample)) {
            return false;
        }
        sum += sample;
    }

    *raw = (uint16_t)(sum / NTC_SAMPLES);
    return true;
}

void ntc_sample_all(void)
{
    for (uint32_t channel = 0u; channel < NTC_CHANNEL_COUNT; channel++) {
        uint16_t raw;

        if (ntc_read_raw((ntc_channel_t)channel, &raw)) {
            ntc_raw[channel] = raw;
        }
    }
}
