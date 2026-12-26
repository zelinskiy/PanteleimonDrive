#include "pin.h"

void pin_configure(const pin_setup_t *setup)
{
    volatile uint32_t *config = setup->pin < 8u ? &setup->port->CRL : &setup->port->CRH;
    const uint32_t shift = (setup->pin % 8u) * 4u;

    pin_write(setup->port, setup->pin, setup->output_high);
    *config = (*config & ~(0xFu << shift)) | ((uint32_t)setup->mode << shift);
}

void pin_configure_all(const pin_setup_t *setups, uint32_t count)
{
    for (uint32_t i = 0u; i < count; i++) {
        pin_configure(&setups[i]);
    }
}
