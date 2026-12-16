/* ownership-aliases.cy — reads and deletes through a second name.
 *
 * Alias groups: `Box *b = a;` (through casts and `void *` locals too) makes
 * b a second name for a's object; releasing any member releases the group.
 * Copies through `c ? a : null` and through a function that only returns
 * its argument count too, and so does a variable declared outside a loop.
 * Holders: a call that keeps a plain pointer argument in a field of its
 * receiver or in a global (directly, through another method on `this`, or
 * in a constructor), and a direct store `x.F = a` / `g = a`, make that
 * field / global a member too; reading it after the delete warns, and so
 * does calling a method that reads it.  A later call that may change the
 * field, or assigning the holding variable itself, ends the holder.
 * Moving an object into an `owned` parameter that the callee always deletes
 * releases the group, and so does deleting the object (a list) it was
 * moved into.  A delete on only some paths makes a later read through
 * another name warn.  Closures (captured by value), out parameters
 * (`put (&b, a)`), copies of a field a method then deletes (`b = o.Item;
 * o.Reset ()`), and deleting a copy of a borrowed parameter are covered
 * too.  Switch statements are followed case by case.  The negative cases must stay quiet.  One
 * function per case: the first report on a binding silences later ones. */
#include <stdio.h>
#include "list.h"

class Box { int V; Box (int v) { V = v; } };
class Cache {
    Box *Last;
    int Hits;
    void Remember (Box *b) { Last = b; }
    void Own (owned Box *b) { delete Last; Last = b; }
};
Box *g;
void keep (Box *b) { g = b; }

int read_alias_after_delete () {
    Box *a = new Box (1);
    Box *b = a;
    delete a;
    return b.V;                              /* WARN */
}

int read_root_after_alias_delete () {
    Box *a = new Box (2);
    Box *b = a;
    delete b;
    return a.V;                              /* WARN */
}

void delete_twice_through_alias () {
    Box *a = new Box (3);
    Box *b = a;
    delete a;
    delete b;                                /* WARN */
}

int through_void_star () {
    Box *a = new Box (4);
    void *v = a;
    Box *c = (Box *) v;
    delete a;
    return c.V;                              /* WARN */
}

int alias_cleared () {
    Box *a = new Box (5);
    Box *b = a;
    b = null;
    delete a;
    return b == null;                        /* b no longer names it */
}

int alias_repointed () {
    Box *a = new Box (6);
    Box *other = new Box (7);
    Box *b = a;
    b = other;                               /* b leaves the group */
    delete a;
    int v = b.V;
    delete other;
    return v;
}

int alias_read_before_delete () {
    Box *a = new Box (8);
    Box *b = a;
    int v = b.V;
    delete a;
    return v;
}

int held_in_field () {
    Cache c;
    Box *b = new Box (9);
    c.Remember (b);
    delete b;
    return c.Last.V;                         /* WARN */
}

int held_field_cleared () {
    Cache c;
    Box *b = new Box (10);
    c.Remember (b);
    c.Last = null;
    delete b;
    return c.Last == null;
}

int other_field_fine () {
    Cache c;
    Box *b = new Box (11);
    c.Remember (b);
    delete b;
    return c.Hits;                           /* not the field that holds b */
}

int held_through_pointer_receiver () {
    Cache *cp = new Cache ();
    Box *b = new Box (12);
    cp.Remember (b);
    delete b;
    int v = cp.Last.V;                       /* WARN */
    delete cp;
    return v;
}

int held_in_global () {
    Box *b = new Box (13);
    keep (b);
    delete b;
    return g.V;                              /* WARN */
}

int owned_store_is_a_hand_over () {
    Cache c;
    c.Last = null;
    Box *b = new Box (14);
    c.Own (move b);
    int v = c.Last.V;                        /* c owns it now: fine */
    delete c.Last;
    return v;
}

class Chain {
    Box *Last;
    void Store (Box *b) { Last = b; }
    void Remember (Box *b) { Store (b); }
    int Peek () { return Last.V; }
    void Forget () { Last = null; }
};
class View { Box *Src; View (Box *b) { Src = b; } };
struct Hold { Box *P; };
Box *same (Box *x) { return x; }
void take (owned Box *b) { delete b; }

int alias_through_ternary (int k) {
    Box *a = new Box (15);
    Box *b = k > 0 ? a : null;
    delete a;
    return b.V;                              /* WARN */
}

int alias_through_identity () {
    Box *a = new Box (16);
    Box *b = same (a);
    delete a;
    return b.V;                              /* WARN */
}

int alias_carried_by_loop () {
    Box *keep = null;
    int s = 0;
    for (int i = 0; i < 2; i++) {
        Box *a = new Box (i);
        if (keep != null) s += keep.V;       /* WARN */
        keep = a;
        delete a;
    }
    return s;
}

int stored_in_field_directly () {
    Cache c;
    Box *b = new Box (17);
    c.Last = b;
    delete b;
    return c.Last.V;                         /* WARN */
}

int stored_in_global_directly () {
    Box *b = new Box (18);
    g = b;
    delete b;
    return g.V;                              /* WARN */
}

int kept_by_constructor () {
    Box *b = new Box (19);
    View *v = new View (b);
    delete b;
    int r = v.Src.V;                         /* WARN */
    delete v;
    return r;
}

int kept_two_calls_deep () {
    Chain c;
    Box *b = new Box (20);
    c.Remember (b);
    delete b;
    return c.Last.V;                         /* WARN */
}

int read_inside_method () {
    Chain c;
    Box *b = new Box (21);
    c.Remember (b);
    delete b;
    return c.Peek ();                        /* WARN */
}

int moved_into_deleting_callee () {
    Box *a = new Box (22);
    Box *b = a;
    take (move a);
    return b.V;                              /* WARN */
}

void double_free_after_switch (int k) {
    Box *a = new Box (23);
    switch (k) { case 1: printf ("one\n"); break; default: break; }
    delete a;
    delete a;                                /* WARN */
}

int holder_cleared_by_method () {
    Chain c;
    Box *b = new Box (24);
    c.Remember (b);
    c.Forget ();
    delete b;
    return c.Last == null;
}

int holder_rebound_by_method () {
    Cache c;
    Box *b = new Box (25);
    Box *d = new Box (26);
    c.Remember (b);
    delete b;
    c.Remember (d);
    int v = c.Last.V;
    delete d;
    return v;
}

int whole_struct_assigned () {
    struct Hold h;
    struct Hold empty;
    empty.P = null;
    Box *a = new Box (27);
    h.P = a;
    h = empty;
    delete a;
    return h.P == null;
}

int holder_base_repointed () {
    Cache *c1 = new Cache ();
    Cache *c2 = new Cache ();
    Box *keepme = new Box (28);
    c2.Last = keepme;
    Cache *c = c1;
    Box *b = new Box (29);
    c.Last = b;
    c = c2;
    delete b;
    int v = c.Last.V;
    delete keepme;
    delete c1;
    delete c2;
    return v;
}

void delete_in_every_case (int k) {
    Box *a = new Box (30);
    switch (k) {
    case 0: delete a; break;
    case 1:
    case 2: delete a; break;
    default: delete a;
    }
}

class Owner {
    Box *Item;
    int N;
    Owner () { Item = new Box (0); }
    ~Owner () { delete Item; }
    void Reset () { delete Item; Item = new Box (1); }
    void Touch () { N++; }
};
void put (Box **slot, Box *b) { *slot = b; }
void zap (Box *b) { void *p = b; delete (Box *) p; }  /* WARN */
void eat (owned Box *b) { Box *c = b; delete c; }

Box *kept;
int read_after_some_path_delete (int k) {
    Box *a = new Box (31);
    Box *b = a;
    if (k > 0) delete a;
    else kept = a;
    return b.V;                              /* WARN */
}

int closure_after_delete () {
    Box *a = new Box (32);
    Func<int()> f = () => a.V;
    delete a;
    return f ();                             /* WARN */
}

int out_param_after_delete () {
    Box *a = new Box (33);
    Box *b = null;
    put (&b, a);
    delete a;
    return b.V;                              /* WARN */
}

int alias_after_owning_list_deleted () {
    auto l = new List<owned Box*>();
    Box *a = new Box (34);
    Box *b = a;
    l.Add (move a);
    delete l;
    return b.V;                              /* WARN */
}

int field_copy_after_reset () {
    Owner o;
    Box *b = o.Item;
    o.Reset ();
    return b.V;                              /* WARN */
}

int field_copy_untouched () {
    Owner o;
    Box *b = o.Item;
    o.Touch ();
    return b.V;
}

int field_copy_reread () {
    Owner o;
    Box *b = o.Item;
    o.Reset ();
    b = o.Item;
    return b.V;
}

int popped_before_list_deleted () {
    auto l = new List<owned Box*>();
    Box *a = new Box (35);
    Box *b = a;
    l.Add (move a);
    Box *t = l.Pop ();
    delete l;
    int v = b.V;
    delete t;
    return v;
}

int out_param_refilled () {
    Box *a = new Box (36);
    Box *c = new Box (37);
    Box *b = null;
    put (&b, a);
    delete a;
    put (&b, c);
    int v = b.V;
    delete c;
    return v;
}

void owned_param_deleted_via_copy () {
    Box *a = new Box (38);
    eat (move a);
}

int main () { return 0; }
