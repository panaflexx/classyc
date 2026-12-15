/* dict-ownership.cy — what the ownership pass reports for dicts.
 *
 * A dict a brace literal, json (text) or new dict (N) makes is owned by its
 * variable: forgetting `delete` is a leak, and a use after `delete` is an
 * error.  `dict t = cfg.tags;` and `dict b = a;` are views of a tree another
 * variable owns: deleting a view is an error, and so is using one after its
 * owner was deleted or after a store replaced the value it points to.
 * One function per case: the first report on a binding silences later ones. */
#include <stdio.h>

class Box { int V; };

int leak_literal () {
    dict cfg = { "host": "x" };                    /* WARN */
    return (int) cfg.Length ();
}

int leak_parse (String text) {
    dict p = json (text);                          /* WARN */
    return p == 0;
}

int leak_in_loop () {
    int n = 0;
    for (int i = 0; i < 3; i++) {
        dict d = { "n": 1 };                       /* WARN */
        n += (int) d.n;
    }
    return n;
}

int leak_after_serialize () {
    dict d = { "n": 1 };                           /* WARN */
    printf ("%s\n", json (d));                     /* json (d) only reads d */
    return 0;
}

dict returned () {
    dict d = { "n": 1 };
    return d;                                      /* the caller owns it */
}

int deleted_fine () {
    dict a = { "x": 1 };
    defer delete a;
    dict b = { "y": 2 };
    a["in"] = b;                                   /* stores a copy of b */
    delete b;
    return (int) a.x;
}

int use_after_delete () {
    dict d = { "port": 1 };
    delete d;
    return (int) d.port;                           /* WARN */
}

int view_after_owner_delete () {
    dict cfg = { "tags": [1, 2] };
    dict tags = cfg.tags;
    delete cfg;
    return (int) tags.Length ();                   /* WARN */
}

int alias_after_owner_delete () {
    dict cfg = { "n": 1 };
    dict same = cfg;
    delete cfg;
    return (int) same.n;                           /* WARN */
}

int view_after_replace () {
    dict cfg = { "tags": [1, 2], "host": "x" };
    defer delete cfg;
    dict tags = cfg.tags;
    cfg["host"] = "y";                             /* another key: tags is fine */
    int n = (int) tags.Length ();
    cfg.tags = 5;                                  /* frees the old tags array */
    return n + (int) tags.Length ();               /* WARN */
}

int view_of_view_replaced () {
    dict cfg = { "db": { "opts": { "ssl": 1 }, "port": 5432 } };
    defer delete cfg;
    dict db = cfg["db"];
    dict opts = db.opts;                           /* cfg.db.opts */
    db.opts = 0;                                   /* replaced through the view db */
    int port = (int) db.port;                      /* db itself is fine */
    return port + (int) opts.ssl;                  /* WARN */
}

int maybe_replaced (int c) {
    dict cfg = { "tags": [1] };
    defer delete cfg;
    dict tags = cfg.tags;
    if (c) cfg.tags = 1;                           /* on one path only */
    return (int) tags.Length ();                   /* not reported */
}

int view_repointed () {
    dict cfg = { "tags": [1], "n": 3 };
    defer delete cfg;
    dict t = cfg.tags;
    t = cfg.n;                                     /* now a view of cfg.n */
    cfg.tags = 2;
    return (int) t;
}

int delete_view () {
    dict cfg = { "tags": [1] };
    defer delete cfg;
    dict tags = cfg.tags;
    delete tags;                                   /* WARN */
    return 0;
}

int defer_delete_alias () {
    dict cfg = { "n": 1 };
    defer delete cfg;
    dict b = cfg;
    defer delete b;                                /* WARN */
    return (int) b.n;
}

int deferred_then_reassigned () {
    dict m = {};
    defer delete m;
    delete m;
    m = { "p": 1 };                                /* the defer frees this one */
    return (int) m.p;
}

int deferred_overwrite () {
    dict m = {};
    defer delete m;
    m = { "p": 1 };                                /* WARN */ /* the {} is lost */
    return (int) m.p;
}

int deferred_pointer_reassigned () {
    Box *b = new Box ();
    defer delete b;
    delete b;
    b = new Box ();
    return b.V;
}

void consume (dict d) { delete d; }               /* releases the caller's dict */
int show (dict d) { return (int) d.Length (); }   /* only reads it */

int use_after_callee_delete () {
    dict cfg = { "n": 1 };
    show (cfg);
    consume (cfg);
    return (int) cfg.n;                            /* WARN */
}
