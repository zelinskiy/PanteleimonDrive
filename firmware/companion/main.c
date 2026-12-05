/* Companion computer (STM32N6 role): link, fake vision, payloads. */
#include "FreeRTOS.h"
#include "task.h"
#include "board.h"
#include "drive_policy.h"
#include "mav.h"

#define UNLOCK_PULSE_MS 3000u

static volatile uint32_t vision_ms;
static volatile bool path_clear = true;
static volatile bool obstacle;      /* injected from the console */
static volatile bool vision_hung;   /* injected from the console */
static volatile bool driving;
static volatile uint32_t unlock_until_ms;

/* Stands in for camera -> ISP -> NPU. Replace with real inference later. */
static void vision_task(void *arg)
{
    (void)arg;
    for (;;) {
        if (!vision_hung) {
            path_clear = !obstacle;
            vision_ms = now_ms();
        }
        vTaskDelay(pdMS_TO_TICKS(100));
    }
}

static void send_heartbeat(void)
{
    mavlink_message_t msg = {0};
    mavlink_msg_heartbeat_pack(COMPANION_SYSID, MAV_COMP_ID_ONBOARD_COMPUTER, &msg,
                               MAV_TYPE_ONBOARD_CONTROLLER, MAV_AUTOPILOT_INVALID,
                               0, 0, MAV_STATE_ACTIVE);
    mav_send(&msg);
}

static void send_velocity(float speed_mps)
{
    mavlink_message_t msg = {0};
    /* 0x05E7: use vx/vy/vz and yaw rate, ignore everything else. */
    mavlink_msg_set_position_target_local_ned_pack(
        COMPANION_SYSID, MAV_COMP_ID_ONBOARD_COMPUTER, &msg, now_ms(),
        AUTOPILOT_SYSID, MAV_COMP_ID_AUTOPILOT1, MAV_FRAME_BODY_NED, 0x05E7,
        0, 0, 0, speed_mps, 0, 0, 0, 0, 0, 0, 0);
    mav_send(&msg);
}

/* Sole owner of the MAVLink UART and of the lock output. */
static void link_task(void *arg)
{
    (void)arg;
    mavlink_message_t msg = {0};
    mavlink_status_t status;
    DriveInput in = {0};
    const char *state = "";
    uint32_t next_heartbeat = 0, next_velocity = 0;

    for (;;) {
        uint8_t buf[64];
        size_t n;
        while ((n = link_read(buf, sizeof buf)) > 0) {
            for (size_t i = 0; i < n; i++) {
                if (!mavlink_parse_char(MAVLINK_COMM_0, buf[i], &msg, &status))
                    continue;
                if (msg.msgid != MAVLINK_MSG_ID_HEARTBEAT ||
                    msg.sysid != AUTOPILOT_SYSID ||
                    msg.compid != MAV_COMP_ID_AUTOPILOT1)
                    continue;
                in.autopilot_ms = now_ms();
                in.autopilot_guided = mavlink_msg_heartbeat_get_custom_mode(&msg) == ROVER_GUIDED;
                in.autopilot_armed = mavlink_msg_heartbeat_get_base_mode(&msg) &
                                     MAV_MODE_FLAG_SAFETY_ARMED;
            }
        }

        /* Read vision_ms first so that it can never be newer than now. */
        in.vision_ms = vision_ms;
        in.path_clear = path_clear;
        in.now_ms = now_ms();
        DriveOutput out = drive_policy(&in);

        if (out.send_heartbeat && (int32_t)(in.now_ms - next_heartbeat) >= 0) {
            send_heartbeat();
            next_heartbeat = in.now_ms + 1000;
        }
        if (out.send_velocity && (int32_t)(in.now_ms - next_velocity) >= 0) {
            send_velocity(out.speed_mps);
            next_velocity = in.now_ms + 200;
        }
        driving = out.send_velocity && out.speed_mps > 0.0f;

        const char *next = !out.send_heartbeat ? "state: VISION STALE, heartbeat withheld"
                         : !out.send_velocity  ? "state: WAITING for armed GUIDED autopilot"
                         : out.speed_mps > 0   ? "state: DRIVING"
                                               : "state: STOPPED for obstacle";
        if (next != state) console_line(state = next);

        bool unlocked = unlock_until_ms != 0 && (int32_t)(unlock_until_ms - in.now_ms) > 0;
        if (!unlocked && unlock_until_ms != 0) {
            unlock_until_ms = 0;
            console_line("lock: released");
        }
        pin_write(PIN_LOCK, unlocked);

        vTaskDelay(pdMS_TO_TICKS(10));
    }
}

static void console_task(void *arg)
{
    (void)arg;
    bool lights = false;
    console_line("PanteleimonDrive companion");
    console_line("o=obstacle h=hang vision u=unlock l=lights");
    for (;;) {
        switch (console_getc()) {
        case 'o': obstacle = !obstacle; break;
        case 'h': vision_hung = !vision_hung; break;
        case 'l':
            lights = !lights;
            pin_write(PIN_LIGHTS, lights);
            console_line(lights ? "lights: on" : "lights: off");
            break;
        case 'u':
            /* Placeholder for the one-time code check (DLV-009). */
            if (driving) {
                console_line("lock: refused while driving");
            } else {
                unlock_until_ms = now_ms() + UNLOCK_PULSE_MS;
                console_line("lock: unlock pulse");
            }
            break;
        default: break;
        }
    }
}

int main(void)
{
    board_init();
    console_init();
    link_init();
    xTaskCreate(link_task, "link", 1024, NULL, 3, NULL);
    xTaskCreate(vision_task, "vision", 256, NULL, 2, NULL);
    xTaskCreate(console_task, "console", 256, NULL, 1, NULL);
    vTaskStartScheduler();
    for (;;) {}
}
