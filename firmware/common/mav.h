#ifndef MAV_H
#define MAV_H

#define MAVLINK_COMM_NUM_BUFFERS 1
#include <common/mavlink.h>
#include "board.h"

#define AUTOPILOT_SYSID 1
/* ArduPilot's GCS failsafe only counts heartbeats from MAV_GCS_SYSID. */
#define COMPANION_SYSID 245

/* ArduRover custom_mode values. */
#define ROVER_HOLD   4
#define ROVER_GUIDED 15

static inline void mav_send(const mavlink_message_t *msg)
{
    uint8_t buf[MAVLINK_MAX_PACKET_LEN];
    link_write(buf, mavlink_msg_to_send_buffer(buf, msg));
}

#endif
