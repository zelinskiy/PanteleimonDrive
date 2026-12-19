#ifndef CAN_H
#define CAN_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint32_t id;
    uint8_t length;
    uint8_t data[8];
} can_frame_t;

bool can_init(uint32_t filter_standard_id);
bool can_receive(can_frame_t *frame);

#endif
