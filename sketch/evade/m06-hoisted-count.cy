/* EVADE midopt: loop bound hoisted from Count; a callback removes elements mid-loop. */
#include <stdio.h>
#include <stdlib.h>
#include "list.h"
class Node { int V; Node *Next; };
int opaque(int x) { return x; }               /* values the optimizer can't see through */
int main() {
    List<int> l;
    for (int k = 1; k <= 4; k++) l.Add(k);
    List<int> *lp = &l;
    Func<void()> trim = () => { lp.RemoveAt(0); };
    int n = l.Count(), s = 0;
    try {
        for (int i = 0; i < n; i++) {
            if (i == 1) trim();
            s += l[i];                        /* BUG at i == 3 */
        }
        printf("REACHED %d\n", s);
    } catch (OutOfBoundsException e) { printf("CAUGHT\n"); }
    return 0;
}
