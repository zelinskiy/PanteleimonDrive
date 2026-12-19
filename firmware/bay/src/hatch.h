#ifndef HATCH_H
#define HATCH_H

#include <stdbool.h>

void hatch_open(void);
void hatch_close(void);
void hatch_update(void);
bool hatch_is_closed(void);

#endif
