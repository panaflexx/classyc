/* -fobject-guards: run-time use-after-free and double-free checks on `new` objects. */
// FLAGS: -fobject-guards
#include <stdio.h>
class Box { int V; Box(int v) { V = v; } };
void dispose(Box *b) { delete b; }            /* frees, but can't null the caller's pointer */

int use(int free_it) {
    Box *p = new Box(5);
    if (free_it) dispose(p);
    return p.V;                               /* maybe freed: a guarded dereference */
}

int main() {
    printf("live: %d\n", use(0));
    try { use(1); } catch (Exception e) { printf("freed: %s\n", e.ToString()); }

    Box *a = new Box(1);
    Box *b = a;
    delete a;
    try { delete b; } catch (Exception e) { printf("alias delete: %s\n", e.ToString()); }

    /* not covered: a read through an alias right after delete isn't a guarded site */
    Box *c = new Box(2);
    Box *alias = c;
    delete c;
    printf("alias read after delete is not checked (undefined behaviour)\n");
    return 0;
}
