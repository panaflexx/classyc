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

/* `throw x` hands x to the handler: no leak, and a deleted x is a UAF.
   An object that isn't thrown still leaks at the throw. */
class Err : Exception {
    int Code;
    Err () : base ("err") { Code = 0; }
};

void throw_prepared () {
    Err *e = new Err ();
    e.Code = 7;
    throw e;
}

void throw_moved () {
    Err *e = new Err ();
    throw move e;
}

void throw_after_delete () {
    Err *e = new Err ();
    delete e;
    throw e;                               /* WARN */
}

void throw_leaves_other () {
    Err *kept = new Err ();                /* WARN */
    Err *e = new Err ();
    throw e;
}

/* A throw inside `try` goes to its handlers first: a handler that deletes
   the object covers it, and only a catch (Exception ...) keeps the throw
   from leaving the function. */
class Narrow : Exception {
    Narrow () : base ("narrow") { }
};

Res *handler_deletes (int bad) {
    Res *p = new Res ();
    try {
        if (bad) throw new Narrow ();
    } catch (Exception e) {
        delete p;
        throw;
    }
    return p;
}

Res *narrow_catch_leaks (int bad) {
    Res *p = new Res ();                   /* WARN */
    try {
        if (bad) throw new Err ();
    } catch (Narrow e) {
        delete p;
        throw;
    }
    return p;
}

void handler_forgets (int bad) {
    Res *p = new Res ();                   /* WARN */
    try {
        if (bad) throw new Narrow ();
        delete p;
    } catch (Exception e) {
        printf ("caught\n");
    }
}

int caught_locally () {
    try {
        Err *e = new Err ();
        throw e;
    } catch (Exception x) {
        return 1;
    }
    return 0;
}

int main () {
    return compare_after_delete ();
}
