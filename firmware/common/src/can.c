#include "can.h"

#include "stm32f1xx.h"
#include "tick.h"

#define CAN_INIT_TIMEOUT_MS 10u

#define BIT_TIME_SJW_TQ  1u
#define BIT_TIME_TS1_TQ  13u
#define BIT_TIME_TS2_TQ  2u
#define BIT_TIME_PRESCALER 1u

#define FILTER_STANDARD_ID_MASK (0x7FFu << CAN_RI0R_STID_Pos)

static bool wait_for_init_ack(bool want_set)
{
    const uint32_t start = board_ticks_ms();

    while (((CAN1->MSR & CAN_MSR_INAK) != 0u) != want_set) {
        if (board_ticks_ms() - start > CAN_INIT_TIMEOUT_MS) {
            return false;
        }
    }
    return true;
}

bool can_init(uint32_t filter_standard_id)
{
    CAN1->MCR = (CAN1->MCR & ~CAN_MCR_SLEEP) | CAN_MCR_INRQ;
    if (!wait_for_init_ack(true)) {
        return false;
    }

    CAN1->BTR = ((BIT_TIME_SJW_TQ - 1u) << CAN_BTR_SJW_Pos) |
                ((BIT_TIME_TS1_TQ - 1u) << CAN_BTR_TS1_Pos) |
                ((BIT_TIME_TS2_TQ - 1u) << CAN_BTR_TS2_Pos) |
                (BIT_TIME_PRESCALER - 1u);

    CAN1->FMR |= CAN_FMR_FINIT;
    CAN1->FA1R = 0u;
    CAN1->FM1R = 0u;
    CAN1->FS1R = 1u;
    CAN1->FFA1R = 0u;
    CAN1->sFilterRegister[0].FR1 = filter_standard_id << CAN_RI0R_STID_Pos;
    CAN1->sFilterRegister[0].FR2 = FILTER_STANDARD_ID_MASK | CAN_RI0R_IDE | CAN_RI0R_RTR;
    CAN1->FA1R = 1u;
    CAN1->FMR &= ~CAN_FMR_FINIT;

    CAN1->MCR &= ~CAN_MCR_INRQ;
    return wait_for_init_ack(false);
}

bool can_receive(can_frame_t *frame)
{
    if ((CAN1->RF0R & CAN_RF0R_FMP0) == 0u) {
        return false;
    }

    const CAN_FIFOMailBox_TypeDef *mailbox = &CAN1->sFIFOMailBox[0];
    const uint32_t low = mailbox->RDLR;
    const uint32_t high = mailbox->RDHR;

    frame->id = mailbox->RIR >> CAN_RI0R_STID_Pos;
    frame->length = (uint8_t)(mailbox->RDTR & CAN_RDT0R_DLC);
    for (uint32_t i = 0u; i < 4u; i++) {
        frame->data[i] = (uint8_t)(low >> (8u * i));
        frame->data[4u + i] = (uint8_t)(high >> (8u * i));
    }

    CAN1->RF0R = CAN_RF0R_RFOM0;
    return true;
}
