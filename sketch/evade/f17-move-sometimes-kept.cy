/* FALSE-POSITIVE PROBE: moved to an owned parameter that deletes on one path only and keeps it on the other.  (correct program: must compile silently, run clean) */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
List<owned Box*> *keepers;
void maybe(owned Box *b) { if (b.V < 0) delete b; else keepers.Add(move b); }
int main() {
    keepers = new List<owned Box*>();
    Box *a = new Box(17);
    Box *alias = a;
    maybe(move a);
    printf("OK %d\n", alias.V);
    delete keepers;
    return 0;
}
