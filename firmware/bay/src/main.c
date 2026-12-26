#include "board.h"
#include "can.h"
#include "hatch.h"

#define CAN_ID_HATCH_COMMAND 0x110u
#define HATCH_CMD_CLOSE 0u
#define HATCH_CMD_OPEN  1u

static void handle_command(const can_frame_t *frame)
{
    if (frame->id != CAN_ID_HATCH_COMMAND || frame->length < 1u) {
        return;
    }
    if (frame->data[0] == HATCH_CMD_OPEN) {
        hatch_open();
    } else if (frame->data[0] == HATCH_CMD_CLOSE) {
        hatch_close();
    }
}

int main(void)
{
    board_init();
    can_init(CAN_ID_HATCH_COMMAND);

    for (;;) {
        board_wait_for_tick();
        hatch_update();

        can_frame_t frame;
        if (can_receive(&frame)) {
            handle_command(&frame);
        }
    }
}
