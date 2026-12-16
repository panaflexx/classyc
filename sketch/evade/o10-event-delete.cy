/* EVADE: an Event handler deletes the captured object; fire twice. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
class Bus { Event<void(int)> Ping; };
int main() {
    Bus bus;
    Box *b = new Box(10);
    bus.Ping += (int n) => { delete b; };    /* BUG */
    bus.Ping(1);
    bus.Ping(2);
    printf("REACHED\n");
    return 0;
}
