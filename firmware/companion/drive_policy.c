#include "drive_policy.h"

#define CRUISE_MPS 0.8f

DriveOutput drive_policy(const DriveInput *in)
{
    DriveOutput out = {false, false, 0.0f};

    /* The heartbeat vouches for the vision pipeline, not just for the CPU. */
    if (in->now_ms - in->vision_ms > VISION_STALE_MS)
        return out;
    out.send_heartbeat = true;

    bool autopilot_alive = in->autopilot_ms != 0 &&
                           in->now_ms - in->autopilot_ms <= AUTOPILOT_STALE_MS;

    /* Never changes the autopilot mode: leaving HOLD is a human decision. */
    if (autopilot_alive && in->autopilot_guided && in->autopilot_armed) {
        out.send_velocity = true;
        out.speed_mps = in->path_clear ? CRUISE_MPS : 0.0f;
    }
    return out;
}
