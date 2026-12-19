#include "board.h"
#include "can.h"
#include "lock.h"
#include "ntc.h"

#define CAN_ID_OPEN_LOCKER 0x100u
#define OPEN_LOCKER_COMMAND 1u
#define NTC_SAMPLE_PERIOD_MS 100u

static bool is_open_locker(const can_frame_t *frame)
{
    return frame->id == CAN_ID_OPEN_LOCKER 
        && frame->length >= 1u 
        && frame->data[0] == OPEN_LOCKER_COMMAND;
}

int main(void)
{
    board_init();
    can_init(CAN_ID_OPEN_LOCKER);

    uint32_t last_ntc_sample_ms = board_ticks_ms();

    for (;;) {
        board_wait_for_tick();
        lock_update();

        if (board_ticks_ms() - last_ntc_sample_ms >= NTC_SAMPLE_PERIOD_MS) {
            last_ntc_sample_ms = board_ticks_ms();
            ntc_sample_all();
        }

        can_frame_t frame;
        if (can_receive(&frame) && is_open_locker(&frame)) {
            lock_open();
        }
    }
}
