/* Test 140: Class value inside List, Map, Set and copied out again */
#include <stdio.h>
#include "list.h"
#include "map.h"
class Pers { String Name; int Age; };
Pers mk(int i) { Pers p; p.Name = f"p{i}"; p.Age = i; return p; }
int main() {
    auto l = List<Pers>();
    for (int i = 0; i < 100; i++) l.Add(mk(i));
    auto m = Map<String, Pers>();
    for (auto p in l) m[p.Name] = p;
    Pers got = m["p42"];
    got.Name = "mutated";
    printf("%s %s %d\n", m["p42"].Name, got.Name, (int) m.Count());
    l.Clear();
    printf("%d %s\n", (int) l.Count(), m["p99"].Name);
    return 0;
}
