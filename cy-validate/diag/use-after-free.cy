/* use-after-free.cy — what may and may not follow a delete / free.
 *
 * `delete p` and `move p` set p to null, so testing p against null afterwards
 * is fine (bugs/020); dereferencing it is still an error.  One function per
 * case: the first report on a binding silences later ones. */
#include <stdio.h>
#include <stdlib.h>

class Res { int Fd; };

int compare_after_delete () {
    Res *q = new Res ();
    delete q;
    return q == 0 && !q && !(0 != q) ? 0 : 1;
}

int deref_after_delete () {
    Res *q = new Res ();
    delete q;
    return q->Fd;                          /* WARN */
}

int deref_after_null_test () {
    Res *q = new Res ();
    delete q;
    if (!q) printf ("null\n");
    return q->Fd;                          /* WARN */
}

int deref_after_free () {
    char *m = malloc (4);
    free (m);
    return *m;                             /* WARN */
}

int main () {
    return compare_after_delete ();
}
