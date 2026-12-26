#include "hatch.h"

#include "board.h"
#include "gpio_map.h"

#define LATCH_PULSE_MS         500u
#define CLOSE_TIMEOUT_MS       5000u
#define REED_DEBOUNCE_MS       20u

static bool latch_pulse_active;
static uint32_t latch_pulse_start_ms;

static bool motor_running;
static uint32_t motor_start_ms;

static bool reed_closed_stable;
static bool reed_closed_candidate;
static uint32_t reed_candidate_since_ms;

static bool reed_closed_raw(void)
{
    return pin_read(HAT_CLOSED_IN_PORT, HAT_CLOSED_IN_PIN) == (HAT_CLOSED_IN_CLOSED_LEVEL != 0);
}

static void motor_set(bool on)
{
    motor_running = on;
    pin_write(HAT_SERVO_PORT, HAT_SERVO_PIN, on == HAT_SERVO_ACTIVE_HIGH);
}

void hatch_open(void)
{
    motor_set(false);
    latch_pulse_start_ms = board_ticks_ms();
    latch_pulse_active = true;
    pin_write(HAT_LOCK_CMD_PORT, HAT_LOCK_CMD_PIN, HAT_LOCK_CMD_ACTIVE_HIGH);
}

void hatch_close(void)
{
    if (reed_closed_stable) {
        return;
    }
    motor_start_ms = board_ticks_ms();
    motor_set(true);
}

void hatch_update(void)
{
    const uint32_t now = board_ticks_ms();

    if (latch_pulse_active && now - latch_pulse_start_ms >= LATCH_PULSE_MS) {
        latch_pulse_active = false;
        pin_write(HAT_LOCK_CMD_PORT, HAT_LOCK_CMD_PIN, !HAT_LOCK_CMD_ACTIVE_HIGH);
    }

    const bool raw = reed_closed_raw();
    if (raw != reed_closed_candidate) {
        reed_closed_candidate = raw;
        reed_candidate_since_ms = now;
    } else if (raw != reed_closed_stable && now - reed_candidate_since_ms >= REED_DEBOUNCE_MS) {
        reed_closed_stable = raw;
    }

    if (motor_running && (reed_closed_stable || now - motor_start_ms >= CLOSE_TIMEOUT_MS)) {
        motor_set(false);
    }
}

bool hatch_is_closed(void)
{
    return reed_closed_stable;
}
