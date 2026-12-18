/* ownership-lattice.cy — CODEREVIEW-20261217 §2.1–2.3 analyzer fixes.
 * Each marked line must draw a diagnostic; unmarked lines must not. */
#include <stdlib.h>

class Box { int V; Box (int v) { V = v; } };
class Err : Exception { Err (String m) : base (m) { } };
void h (char *p);
void touch (Box *b);
void take (owned Box *b) { delete b; }
void escape (char *p) { h (p); }

/* ── §2.1: associative, sound lattice join ── */

/* Lent + Released: a later read may be after the free, and freeing again is
   a risk (a warning, not a hard "already escaped" error). */
void lent_then_freed_use (int a, int b) {
    char *p = malloc (8);
    if (a) h (p);
    if (b) h (0); else free (p);
    h (p);                                      /* WARN */
}
void lent_then_freed_free (int a, int b) {
    char *p = malloc (8);
    if (a) h (p);
    if (b) h (0); else free (p);
    free (p);                                   /* WARN */
}

/* Released + Detached: both paths disposed of the object (no false leak),
   but a later read may still be after the free. */
char *freed_or_escaped_use (int a) {
    char *p = malloc (8);
    if (a) free (p); else escape (p);
    h (p);                                      /* WARN */
    return 0;
}
char *freed_or_escaped_free (int a) {
    char *p = malloc (8);
    if (a) free (p); else escape (p);
    free (p);                                   /* WARN */
    return 0;
}

/* MaybeOwned + Released keeps "may be freed" (was collapsed to MaybeOwned). */
void maybe_owned_then_freed_use (int a, int b) {
    char *p = malloc (8);
    if (a) escape (p);
    if (b) free (p);
    h (p);                                      /* WARN */
}

/* ── §2.2: alias-group members, `=` vs move, repointed aliases ── */

void take_alias_without_move () {
    owned auto a = new Box (1);
    Box *b = a;
    take (b);                                   /* WARN */
}

Box *return_alias () {
    Box *a = new Box (2);
    Box *b = a;
    return b;
}

void assign_alias_to_managed (int c) {
    owned auto a = new Box (3);
    Box *b = 0;
    if (c) b = a;
    touch (b);
}

void repointed_alias_double_free () {
    Box *a = new Box (4), *other = new Box (5);
    Box *b = a;
    b = other;
    delete a;
    delete other;
    delete b;                                   /* WARN */
}

int repointed_alias_uaf () {
    Box *a = new Box (6), *other = new Box (7);
    Box *b = a;
    b = other;
    delete a;
    delete other;
    return b.V;                                 /* WARN */
}

void self_assign_malloc () {
    char *p = malloc (8);
    p = p;
    free (p);
}

/* ── §2.3: borrowed parameters and `owned` sinks ── */

void give_borrowed_to_owned_local (Box *p) {
    owned Box *g = move p;                      /* WARN */
}

Box *return_borrowed_move (Box *p) {
    return move p;                              /* WARN */
}

void throw_borrowed (Err *p) {
    throw p;                                    /* WARN */
}

void detach_borrowed (Box *p) {
    detach p;                                   /* WARN */
}

void hand_over_twice () {
    Box *b = new Box (8);
    take (move b);
    take (b);                                   /* WARN */
}

void take_after_delete () {
    Box *b = new Box (9);
    delete b;
    take (b);                                   /* WARN */
}

int main () { return 0; }
