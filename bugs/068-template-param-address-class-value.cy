/* 068: a template method that takes the address of a by-value class
 * parameter (the identity guards in Map.Set / List.Set, MAP_EQ) must not
 * give the parameter a private copy: the container adopts the moved value,
 * so the copy's extra String reference leaked on every overwrite. */
#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"

class Pr { String Name; int Age; };
Pr mk(int i) { Pr q; q.Name = f"x{i}"; q.Age = i; return q; }

int main() {
    auto m = Map<int, Pr>();
    for (int i = 0; i < 200; i++) { Pr a = mk(i); m[i % 5] = a; }
    for (int i = 0; i < 200; i++) m.Set(i % 5, mk(i));
    for (int i = 0; i < 200; i++) m.TryAdd(i % 5, mk(i));
    for (int i = 0; i < 200; i++) { Pr g = m.GetOrAdd(i % 7, mk(i)); (void) g; }
    List<Pr> xs;
    for (int i = 0; i < 5; i++) xs.Add(mk(i));
    for (int i = 0; i < 200; i++) xs.Set(i % 5, mk(i));
    for (int i = 0; i < 200; i++) { Pr b = mk(i); xs.Set(i % 5, b); }
    if (strcmp(m[3].Name, "x198") != 0 || strcmp(xs[4].Name, "x199") != 0) {
        printf("FAIL wrong values %s %s\n", m[3].Name, xs[4].Name);
        return 1;
    }
    printf("ok\n");
    return 0;
}
