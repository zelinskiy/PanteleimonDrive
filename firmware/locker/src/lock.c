#include "lock.h"

#include "board.h"
#include "gpio_map.h"

#define LOCK_PULSE_MS    500u
#define LATCH_DEBOUNCE_MS 20u

static bool pulse_active;
static uint32_t pulse_start_ms;

static bool latch_closed_stable;
static bool latch_closed_candidate;
static uint32_t latch_candidate_since_ms;

static bool latch_closed_raw(void)
{
    return pin_read(LATCH_PORT, LATCH_PIN) == (LATCH_CLOSED_LEVEL != 0);
}

void lock_open(void)
{
    pulse_start_ms = board_ticks_ms();
    pulse_active = true;
    pin_write(LOCK_EN_PORT, LOCK_EN_PIN, LOCK_EN_ACTIVE_HIGH);
}

void lock_update(void)
{
    const uint32_t now = board_ticks_ms();

    if (pulse_active && now - pulse_start_ms >= LOCK_PULSE_MS) {
        pulse_active = false;
        pin_write(LOCK_EN_PORT, LOCK_EN_PIN, !LOCK_EN_ACTIVE_HIGH);
    }

    const bool raw = latch_closed_raw();
    if (raw != latch_closed_candidate) {
        latch_closed_candidate = raw;
        latch_candidate_since_ms = now;
    } else if (raw != latch_closed_stable && now - latch_candidate_since_ms >= LATCH_DEBOUNCE_MS) {
        latch_closed_stable = raw;
    }
}

bool lock_is_closed(void)
{
    return latch_closed_stable;
}
