#ifndef LOCK_H
#define LOCK_H

#include <stdbool.h>

void lock_open(void);
void lock_update(void);
bool lock_is_closed(void);

#endif
