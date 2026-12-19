#ifndef CAN_H
#define CAN_H

#include <stdbool.h>
#include <stdint.h>

#define CAN_ID_OPEN_LOCKER 0x100u

typedef struct {
    uint32_t id;
    uint8_t length;
    uint8_t data[8];
} can_frame_t;

bool can_init(void);
bool can_receive(can_frame_t *frame);

#endif
