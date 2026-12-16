/* FALSE-POSITIVE PROBE: delete in every case of a switch, each case breaks.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main(int argc, char **argv) {
    for (int i = 0; i < 3; i++) {
        Box *a = new Box(i);
        switch (i) {
        case 0: printf("OK zero\n"); delete a; break;
        case 1:
        case 2: delete a; break;
        default: delete a;
        }
    }
    return 0;
}
