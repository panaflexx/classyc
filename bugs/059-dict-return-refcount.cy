/* 059: a returned dict carries exactly one reference into the caller, and
 * `delete` of a dict name drops that name's reference.
 *
 * `return d;` used to add a reference on top of the function's own entry
 * (both kept), and the caller's `dict x = f ();` added a third, so x came
 * back with rc 3.  And `delete b;` did nothing while anything else shared
 * the tree, pinning it until the function returned. */
#include <stdio.h>
#include <string.h>

static int rc (dict d) {
    unsigned *h;
    memcpy (&h, &d, sizeof h);
    return h == NULL ? 0 : (int) h[-1];
}

static dict make () { dict d = { "n": 1, "tags": [1, 2] }; return d; }
static dict make_aliased () { dict d = { "n": 2 }; dict b = d; return b; }
static dict tags_of_local () { dict cfg = { "tags": [7, 8], "n": 3 }; return cfg.tags; }
static dict pass_through (dict d) { return d; }

static int fails = 0;
static void expect (int got, int want, const char *what) {
    if (got != want) { printf ("FAIL %s: got %d, want %d\n", what, got, want); fails++; }
}

int main () {
    dict x = make ();
    expect (rc (x), 1, "rc of a returned local");
    expect ((int) x.n, 1, "returned local reads");

    dict a = make_aliased ();
    expect (rc (a), 1, "rc of a returned alias");

    dict t = tags_of_local ();             /* the parent tree is released */
    expect (rc (t), 1, "rc of a returned view");
    expect ((int) t[1], 8, "returned view reads");

    dict p = pass_through (x);
    expect (rc (x), 2, "rc after passing through a borrowed parameter");
    delete p;
    expect (rc (x), 1, "delete drops the second name's reference");

    dict cfg = { "tags": [1], "n": 1 };
    dict tags = cfg.tags;
    dict b = cfg;
    expect (rc (cfg), 2, "rc with two names");
    delete tags;
    expect (rc (cfg.tags), 1, "delete tags drops its reference");
    delete b;
    expect (rc (cfg), 1, "delete b drops its reference");
    expect ((int) cfg.n, 1, "cfg still reads");

    for (int i = 0; i < 1000; i++) { dict y = make (); if ((int) y.n != 1) fails++; }

    if (fails == 0) printf ("ok\n");
    return fails;
}
