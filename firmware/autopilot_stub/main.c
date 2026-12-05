/*
 * NOT ArduRover. Mimics the few behaviours the companion depends on, modelled on
 * Rover/failsafe.cpp, Rover::gcs_failsafe_check and the guided-mode timeout.
 */
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"
#include "mav.h"

#define FS_GCS_TIMEOUT_MS 2000u
#define FS_TIMEOUT_MS     1000u
#define GUIDED_TIMEOUT_MS 3000u

static volatile bool resume_requested;

static void autopilot_task(void *arg)
{
    (void)arg;
    mavlink_message_t msg = {0};
    mavlink_status_t status;
    uint32_t mode = ROVER_GUIDED; /* starts armed and in GUIDED for the demo */
    uint32_t gcs_seen = 0, failsafe_since = 0, target_ms = 0, next_heartbeat = 0;
    float speed = 0.0f;

    console_line("autopilot stub: mode GUIDED (g = operator re-selects GUIDED)");
    for (;;) {
        uint8_t buf[64];
        size_t n;
        while ((n = link_read(buf, sizeof buf)) > 0) {
            for (size_t i = 0; i < n; i++) {
                if (!mavlink_parse_char(MAVLINK_COMM_0, buf[i], &msg, &status))
                    continue;
                if (msg.msgid == MAVLINK_MSG_ID_HEARTBEAT && msg.sysid == COMPANION_SYSID) {
                    gcs_seen = now_ms();
                } else if (msg.msgid == MAVLINK_MSG_ID_SET_POSITION_TARGET_LOCAL_NED &&
                           mode == ROVER_GUIDED) {
                    float vx = mavlink_msg_set_position_target_local_ned_get_vx(&msg);
                    if ((vx > 0) != (speed > 0))
                        console_line(vx > 0 ? "motors: moving" : "motors: stopped by command");
                    speed = vx;
                    target_ms = now_ms();
                }
            }
        }
        uint32_t now = now_ms();

        if (speed > 0 && now - target_ms > GUIDED_TIMEOUT_MS) {
            speed = 0;
            console_line("motors: stopped, target not received");
        }

        /* As in ArduPilot: never triggers before the first heartbeat is seen. */
        if (gcs_seen != 0 && now - gcs_seen >= FS_GCS_TIMEOUT_MS) {
            if (failsafe_since == 0) failsafe_since = now;
            if (mode != ROVER_HOLD && now - failsafe_since > FS_TIMEOUT_MS) {
                mode = ROVER_HOLD;
                speed = 0;
                console_line("GCS Failsafe: mode HOLD");
            }
        } else {
            failsafe_since = 0;
        }

        if (resume_requested) {
            resume_requested = false;
            if (failsafe_since == 0) {
                mode = ROVER_GUIDED;
                console_line("operator: mode GUIDED");
            } else {
                console_line("operator: refused, companion still silent");
            }
        }

        if ((int32_t)(now - next_heartbeat) >= 0) {
            mavlink_msg_heartbeat_pack(AUTOPILOT_SYSID, MAV_COMP_ID_AUTOPILOT1, &msg,
                                       MAV_TYPE_GROUND_ROVER, MAV_AUTOPILOT_ARDUPILOTMEGA,
                                       MAV_MODE_FLAG_SAFETY_ARMED |
                                           MAV_MODE_FLAG_CUSTOM_MODE_ENABLED,
                                       mode, MAV_STATE_ACTIVE);
            mav_send(&msg);
            next_heartbeat = now + 1000;
        }
        vTaskDelay(pdMS_TO_TICKS(10));
    }
}

static void console_task(void *arg)
{
    (void)arg;
    for (;;)
        if (console_getc() == 'g') resume_requested = true;
}

int main(void)
{
    board_init();
    console_init();
    link_init();
    xTaskCreate(autopilot_task, "autopilot", 1024, NULL, 2, NULL);
    xTaskCreate(console_task, "console", 256, NULL, 1, NULL);
    vTaskStartScheduler();
    for (;;) {}
}
