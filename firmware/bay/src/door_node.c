#include "door_node.h"

static door_cmp_t compare(uint32_t a, uint32_t b)
{
    if (a < b) {
        return DOOR_CMP_LESS;
    }
    return a == b ? DOOR_CMP_EQUAL : DOOR_CMP_GREATER;
}

static void feed(door_node_t *node, door_input_t input)
{
    const door_state_t next = door_step_table[node->door][input];
    const bool coil_off = door_lock_table[node->door] && !door_lock_table[next];

    node->door = next;
    node->settling = node->settling || coil_off;
}

static bool accepts(const door_node_t *node, uint32_t own_id,
                    const door_command_t *command)
{
    const bool mine = command->dest_id == own_id && command->dest_trip == node->trip;
    const door_cmp_t trip_cmp = node->has_last ? compare(command->trip, node->last_trip) : DOOR_CMP_EQUAL;
    const door_cmp_t counter_cmp = node->has_last ? compare(command->counter, node->last_counter) : DOOR_CMP_EQUAL;

    return door_accept_table[mine][node->has_last][trip_cmp][counter_cmp];
}

void door_node_start(door_node_t *node)
{
    node->trip = 1u;
    node->has_last = false;
    node->last_trip = 0u;
    node->last_counter = 0u;
    node->settling = true;
    node->door = DOOR_UNKNOWN;
    node->halted = false;
}

void door_node_reset(door_node_t *node)
{
    const uint32_t trip = node->trip;

    door_node_start(node);
    if (trip < UINT32_MAX) {
        node->trip = trip + 1u;
    } else {
        node->trip = trip;
        node->halted = true;
    }
}

bool door_node_receive(door_node_t *node, uint32_t own_id,
                       const door_command_t *command)
{
    if (node->halted || !accepts(node, own_id, command)) {
        return false;
    }
    node->has_last = true;
    node->last_trip = command->trip;
    node->last_counter = command->counter;

    const door_input_t input = door_action_table[command->action];
    if (input != DOOR_IN_NONE) {
        feed(node, input);
    }
    return true;
}

bool door_node_scan(door_node_t *node, bool shut)
{
    if (node->halted) {
        return false;
    }
    switch (door_debounce_table[node->settling][shut]) {
    case DOOR_DEB_CLOSED:
        feed(node, DOOR_IN_SENSOR_CLOSED);
        break;
    case DOOR_DEB_OPENED:
        feed(node, DOOR_IN_SENSOR_OPEN);
        break;
    default:
        break;
    }
    return true;
}

bool door_node_timeout(door_node_t *node)
{
    if (node->halted || !(door_lock_table[node->door] || door_motor_table[node->door])) {
        return false;
    }
    feed(node, DOOR_IN_TIMEOUT);
    return true;
}

bool door_node_settled(door_node_t *node)
{
    if (node->halted || !node->settling) {
        return false;
    }
    node->settling = false;
    return true;
}

bool door_node_status(const door_node_t *node, uint32_t own_id,
                      door_status_t *status)
{
    if (node->halted) {
        return false;
    }
    status->sender_id = own_id;
    status->sender_trip = node->trip;
    status->has_echo = node->has_last;
    status->echo_trip = node->last_trip;
    status->echo_counter = node->last_counter;
    status->door = node->door;
    return true;
}

bool door_node_lock_on(const door_node_t *node)
{
    return door_lock_table[node->door];
}

bool door_node_motor_on(const door_node_t *node)
{
    return door_motor_table[node->door];
}
