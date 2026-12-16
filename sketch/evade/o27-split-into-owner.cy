/* EVADE: a Split list deleted, and its Strings read through a view after. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "list.h"
#include "map.h"
class Box { int V; Box(int v) { V = v; } ~Box() { V = -999; } };
int main() {
    String s = "a,b,c";
    List<String> *parts = s.Split(",");
    List<String> *alias = parts;
    delete parts;
    printf("REACHED %d\n", alias->Count());   /* BUG */
    return 0;
}
