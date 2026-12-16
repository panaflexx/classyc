/* val-099-addr-taken-null.cy — a `new` binding whose address is taken can
 * change behind the analysis (`*pp = null`, a callee writing through `&p`),
 * so its dereferences keep their null check (sketch/evade/m01: before the
 * fix the read segfaulted instead of throwing NullException).
 */
#include <stdio.h>
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class Node { int V; Node(int v) { V = v; } };
void clear(Node **pp) { *pp = null; }

int through_pointer() {
    Node *p = new Node(1);
    Node **pp = &p;
    Node *obj = *pp;                  /* the object, so it can be freed */
    int caught = 0;
    try {
        if (p != null) { *pp = null; printf("%d\n", p.V); }
    } catch (NullException e) { caught = 1; }
    delete obj;
    delete p;                         /* null: a no-op */
    return caught;
}

int through_callee() {
    Node *q = new Node(2);
    Node **qp = &q;
    Node *obj = *qp;
    int caught = 0;
    try { clear(&q); printf("%d\n", q.V); } catch (NullException e) { caught = 1; }
    delete obj;
    delete q;
    return caught;
}

int main() {
    check(through_pointer(), "nulled through a pointer-to-pointer: the dereference throws");
    check(through_callee(), "nulled by a callee through &q: the dereference throws");
    Node *fresh = new Node(5);
    check(fresh.V == 5, "a binding whose address is never taken reads normally");
    delete fresh;
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
