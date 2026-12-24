#ifndef DOOR_NODE_H
#define DOOR_NODE_H

#include <stdbool.h>
#include <stdint.h>

#include "door_table.h"

/* C mirror of DoorNode and its steps in formal/Bay/Node.lean
   and formal/Bay/Table.lean. Every decision comes from the
   generated tables. A step that returns false is not possible
   and leaves the node unchanged. */

typedef struct {
    uint32_t trip;
    bool has_last;
    uint32_t last_trip;
    uint32_t last_counter;
    bool settling;
    door_state_t door;
    bool halted;
} door_node_t;

typedef struct {
    uint32_t dest_id;
    uint32_t dest_trip;
    uint32_t trip;
    uint32_t counter;
    door_action_t action;
} door_command_t;

typedef struct {
    uint32_t sender_id;
    uint32_t sender_trip;
    bool has_echo;
    uint32_t echo_trip;
    uint32_t echo_counter;
    door_state_t door;
} door_status_t;

void door_node_start(door_node_t *node);
void door_node_reset(door_node_t *node);
bool door_node_receive(door_node_t *node, uint32_t own_id,
                       const door_command_t *command);
bool door_node_scan(door_node_t *node, bool shut);
bool door_node_timeout(door_node_t *node);
bool door_node_settled(door_node_t *node);
bool door_node_status(const door_node_t *node, uint32_t own_id,
                      door_status_t *status);
bool door_node_lock_on(const door_node_t *node);
bool door_node_motor_on(const door_node_t *node);

#endif
