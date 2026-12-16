/* dict-ownership.cy — what the compiler reports for dicts.
 *
 * A dict is reference counted (newdocs/11-reflection-json.md, Lifetime):
 * nothing here can leak or dangle, so none of these draw a warning.  The
 * one diagnostic is `delete` of a call's result, which has no reference of
 * its own to drop.  The pointer cases at the end check that `defer delete`
 * still covers a value assigned after an explicit delete. */
#include <stdio.h>
#include <list.h>

class Box { int V; };

int no_delete () {
    dict cfg = { "host": "x" };                    /* released at scope exit */
    return (int) cfg.Length ();
}

int parse_no_delete (String text) {
    dict p = json (text);
    return p == 0;
}

int in_loop () {
    int n = 0;
    for (int i = 0; i < 3; i++) {
        dict d = { "n": 1 };
        n += (int) d.n;
    }
    return n;
}

dict returned () {
    dict d = { "n": 1 };
    return d;                                      /* the caller's scope holds it */
}

int view_after_owner_delete () {
    dict cfg = { "tags": [1, 2] };
    dict tags = cfg.tags;
    delete cfg;                                    /* tags still holds the array */
    return (int) tags.Length ();
}

int view_after_replace () {
    dict cfg = { "tags": [1, 2], "host": "x" };
    dict tags = cfg.tags;
    cfg.tags = 5;                                  /* tags keeps the old array */
    return (int) tags.Length ();
}

int delete_view_and_alias () {
    dict cfg = { "tags": [1], "n": 1 };
    dict tags = cfg.tags;
    dict b = cfg;
    delete tags;                                   /* drops tags' reference only */
    delete b;
    return (int) cfg.n;
}

void consume (dict d) { delete d; }               /* unbinds d: the caller's dict lives */

int after_callee_delete () {
    dict cfg = { "n": 1 };
    consume (cfg);
    return (int) cfg.n;
}

int delete_key () {
    dict cfg = { "n": 1, "tags": [1] };
    dict t = cfg.tags;
    delete cfg.tags;                               /* removes the key; t keeps the array */
    return (int) t.Length () + (int) cfg.Length ();
}

int delete_call_result (List<dict> *rows) {
    delete rows->Get (0);                          /* WARN */
    return 0;
}

int deferred_pointer_reassigned () {
    Box *b = new Box ();
    defer delete b;
    delete b;
    b = new Box ();
    return b.V;
}

int deferred_pointer_overwrite () {
    Box *b = new Box ();
    defer delete b;
    b = new Box ();                                /* WARN */ /* the first Box is lost */
    return b.V;
}
