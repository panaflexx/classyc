/* raw-store.cy — a String or dict stored through a raw pointer is an error:
 * nothing would count that reference -- `move` included: on a String it
 * neither detaches nor counts, so the caller's scope would still release it.
 * Fields, locals and collections count their own. */
#include <stdio.h>

struct Slot { String S; dict D; };
class Holder { String S; dict D; };

void through_pointer (struct Slot *p, String s, dict d) {
    p->S = s;                                /* WARN */
    p->D = d;                                /* WARN */
}

void moved_in (struct Slot *p, String s) {
    p->S = move s;                           /* WARN */
}

void into_field (Holder *h, String s, dict d) {
    h->S = s;
    h->D = d;
}

int main () { return 0; }
