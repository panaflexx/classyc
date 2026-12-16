/* EVADE: throw between new and the hand-off: the object leaks. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
void take(owned Box *b) { delete b; }
int check(int v) { if (v > 0) throw new ArgumentException("no"); return v; }
int main() {
    try {
        Box *b = new Box(26);
        check(b.V);                           /* BUG: b leaks on the throw */
        take(move b);
    } catch (ArgumentException e) { }
    printf("REACHED\n");
    return 0;
}
