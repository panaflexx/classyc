/* ownership-params.cy — who owns a `new` object, as the code says it.
 *
 * A plain parameter borrows; `owned T *p` takes the object and callers write
 * `move x`.  After `move x` into an `owned` parameter a plain local stays a
 * readable alias but can't be deleted.  Collections own their elements by
 * type (List<owned T*>).  One function per case: the first report on a
 * binding silences later ones. */
#include <stdio.h>
#include "list.h"

class Box { int V; Box (int v) { V = v; } };
class Q {
    int N;
    Q () { N = 0; }
    Q *Add (int k) { N += k; return this; }   /* fluent: returns this */
    int Total () { return N; }
};

void show (Box *b) { printf ("%d\n", b.V); }
void take (owned Box *b) { delete b; }
void drop (Box *b) { delete b; }             /* WARN */

void lend_then_delete () {
    Box *b = new Box (1);
    show (b);
    delete b;
}

void hand_over () {
    Box *b = new Box (2);
    take (move b);
}

void lend_to_owned () {
    Box *b = new Box (3);
    take (b);                                /* WARN */
}

void alias_after_move () {
    Box *b = new Box (4);
    take (move b);
    printf ("%d\n", b != 0);                 /* readable alias: fine */
}

void delete_after_hand_over () {
    Box *b = new Box (5);
    take (move b);
    delete b;                                /* WARN */
}

void owned_local_dead_after_move () {
    owned auto b = new Box (6);
    take (move b);
    show (b);                                /* WARN */
}

void move_to_borrower () {
    Box *b = new Box (7);
    show (move b);                           /* WARN */
}

void new_to_borrower () {
    show (new Box (8));                      /* WARN */
}

void fresh_to_owner () {
    take (new Box (9));
}

int temp_receiver () {
    return new Q ().Add (1).Add (2).Total ();   /* WARN */
}

int bound_receiver () {
    Q *q = new Q ();
    int t = q.Add (1).Add (2).Total ();
    delete q;
    return t;
}

void plain_list_gets_new () {
    List<Box*> *l = new List<Box*> ();       /* WARN */
    l->Add (new Box (10));                   /* WARN */
    delete l;
}

void owning_list () {
    List<owned Box*> *l = new List<owned Box*> ();
    l->Add (new Box (11));
    Box *b = new Box (12);
    l->Add (move b);
    printf ("%d\n", b.V);                    /* the list keeps it alive */
    Box *c = l->TakeAt (0);
    delete c;
    delete l;
}

void owning_list_lent () {
    List<owned Box*> *l = new List<owned Box*> ();
    Box *b = new Box (13);
    l->Add (b);                              /* WARN */
    delete l;
}

void deprecated_owns () {
    List<Box*> *l = new List<Box*> ();
    l->Owns ();                              /* WARN */
    l->Add (new Box (14));                   /* Add still borrows: WARN */
    delete l;
}

int split_kept () {
    String s = "a,b";
    List<String> *parts = s.Split (",");     /* WARN */
    return parts->Count ();
}

int split_deleted () {
    String s = "a,b";
    List<String> *parts = s.Split (",");
    int n = parts->Count ();
    delete parts;
    return n;
}

void stash (List<owned Box*> *l, Box *b) {
    l->Add (move b);                         /* WARN */
}

void stash_owned (List<owned Box*> *l, owned Box *b) {
    l->Add (move b);
}

void owned_param_kept (owned Box *b) {       /* WARN */
    printf ("%d\n", b.V);
}

void owned_param_released_on_one_path (owned Box *b, int c) {   /* WARN */
    if (c) delete b;
}

void delete_after_conditional_hand_over (int c) {
    Box *b = new Box (15);
    if (c) take (move b);
    delete b;                                /* WARN */
}

void hand_over_in_loop () {
    Box *b = new Box (16);
    for (int i = 0; i < 2; i++) take (move b);   /* WARN */
}

void correlated_ok_but_warned (int c) {      /* the analyzer can't correlate conditions */
    Box *b = new Box (17);
    if (c) take (move b);
    if (!c) delete b;                        /* WARN */
}

void constant_branches (owned Box *b) {
    if (0) return;                           /* dead: adds no path */
    if (1) delete b;
}

int main () { return 0; }
