#include <stdio.h>
#include "list.h"
#include "map.h"
class P { String Name; int Age; };
int main() {
    List<P> *l = new List<P>();
    P a; a.Name = "ann"; a.Age = 1;
    l.Add(a);
    l[0].Age = 99;                 /* C#: error CS1612 (modifies a copy) */
    l[0].Name = "changed";
    printf("after l[0].X = ...: %s %d\n", l[0].Name, l[0].Age);
    for (P p in l) p.Age = 5;      /* mutate the loop copy? */
    printf("after for-in mutate: %d\n", l[0].Age);
    Map<String, P> *m = new Map<String, P>();
    m["k"] = a;
    m["k"].Age = 7;
    printf("map m[k].Age = %d\n", m["k"].Age);
    delete l; delete m;
    return 0;
}
