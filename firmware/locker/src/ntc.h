#ifndef NTC_H
#define NTC_H

#include <stdbool.h>
#include <stdint.h>

typedef enum {
    NTC_AIR,
    NTC_COLD,
    NTC_HOT,
} ntc_channel_t;

#define NTC_CHANNEL_COUNT 3u

extern volatile uint16_t ntc_raw[NTC_CHANNEL_COUNT];

bool ntc_read_raw(ntc_channel_t channel, uint16_t *raw);
void ntc_sample_all(void);

#endif
