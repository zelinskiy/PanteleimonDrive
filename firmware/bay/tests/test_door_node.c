#include <stdio.h>
#include <string.h>

#include "door_node.h"
#include "door_vectors.h"

static door_node_t from_vec(const door_vec_node_t *v)
{
    door_node_t node;

    node.trip = v->trip;
    node.has_last = v->has_last;
    node.last_trip = v->last_trip;
    node.last_counter = v->last_counter;
    node.settling = v->settling;
    node.door = v->door;
    node.halted = v->halted;
    return node;
}

static bool same_node(const door_node_t *node, const door_vec_node_t *v)
{
    return node->trip == v->trip && node->has_last == v->has_last
        && node->last_trip == v->last_trip
        && node->last_counter == v->last_counter
        && node->settling == v->settling && node->door == v->door
        && node->halted == v->halted;
}

static const char *check(const door_vec_t *v)
{
    door_node_t node = from_vec(&v->before);
    bool done = false;

    switch (v->op) {
    case DOOR_VEC_RECEIVE: {
        const door_command_t command = {
            v->dest_id, v->dest_trip, v->number_trip, v->number_counter, v->action
        };
        done = door_node_receive(&node, DOOR_VEC_OWN_ID, &command);
        break;
    }
    case DOOR_VEC_SCAN:
        done = door_node_scan(&node, v->shut);
        break;
    case DOOR_VEC_TIMEOUT:
        done = door_node_timeout(&node);
        break;
    case DOOR_VEC_SETTLED:
        done = door_node_settled(&node);
        break;
    case DOOR_VEC_RESET:
        door_node_reset(&node);
        done = true;
        break;
    case DOOR_VEC_STATUS: {
        door_status_t status;
        memset(&status, 0, sizeof status);
        done = door_node_status(&node, DOOR_VEC_OWN_ID, &status);
        if (done != !v->refused) {
            return "status presence";
        }
        if (done && (status.sender_id != DOOR_VEC_OWN_ID
                     || status.sender_trip != v->status_trip
                     || status.has_echo != v->status_has_echo
                     || status.echo_trip != v->status_echo_trip
                     || status.echo_counter != v->status_echo_counter
                     || status.door != v->status_door)) {
            return "status fields";
        }
        break;
    }
    }
    if (done != !v->refused) {
        return "refused flag";
    }
    if (!same_node(&node, &v->after)) {
        return "node after";
    }
    if (door_node_lock_on(&node) != v->lock_on) {
        return "lock output";
    }
    if (door_node_motor_on(&node) != v->motor_on) {
        return "motor output";
    }
    return NULL;
}

int main(void)
{
    for (unsigned i = 0; i < DOOR_VECTOR_COUNT; i++) {
        const char *problem = check(&door_vectors[i]);
        if (problem != NULL) {
            printf("FAIL vector %u (op %d): %s\n", i, (int)door_vectors[i].op, problem);
            return 1;
        }
    }
    printf("PASS %u vectors\n", DOOR_VECTOR_COUNT);
    return 0;
}
