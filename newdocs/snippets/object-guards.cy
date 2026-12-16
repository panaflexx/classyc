/* -fobject-guards: run-time use-after-free and double-free checks on `new` objects. */
// FLAGS: -fobject-guards
#include <stdio.h>
class Box { int V; Box(int v) { V = v; } };
void dispose(owned Box *b) { delete b; }      /* frees, but can't null the caller's pointer */

int use(int free_it) {
    Box *p = new Box(5);
    if (free_it) dispose(move p);
    int v = p.V;                              /* maybe freed: a guarded dereference */
    if (!free_it) delete p;
    return v;
}

int main() {
    printf("live: %d\n", use(0));
    try { use(1); } catch (Exception e) { printf("freed: %s\n", e.ToString()); }

    /* an alias local is checked at compile time; a copy kept in an array
       slot isn't, so the second delete is caught here at run time */
    Box *a = new Box(1);
    Box *slot[1];
    slot[0] = a;
    delete a;
    try { delete slot[0]; } catch (Exception e) { printf("slot delete: %s\n", e.ToString()); }
    return 0;
}
