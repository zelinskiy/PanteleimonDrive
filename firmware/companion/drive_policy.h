#ifndef DRIVE_POLICY_H
#define DRIVE_POLICY_H

#include <stdbool.h>
#include <stdint.h>

#define VISION_STALE_MS    500u
#define AUTOPILOT_STALE_MS 3000u

typedef struct {
    uint32_t now_ms;
    uint32_t vision_ms;     /* time of the last vision result */
    uint32_t autopilot_ms;  /* time of the last autopilot heartbeat, 0 = never */
    bool autopilot_guided;
    bool autopilot_armed;
    bool path_clear;
} DriveInput;

typedef struct {
    bool send_heartbeat;
    bool send_velocity;
    float speed_mps;
} DriveOutput;

/* Pure function: no hardware, no RTOS, so it can be unit tested on the host. */
DriveOutput drive_policy(const DriveInput *in);

#endif
