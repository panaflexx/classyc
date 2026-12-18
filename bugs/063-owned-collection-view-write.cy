/* 063: an owning collection seen through its plain (non-owning) type is
 * read-only.
 *
 * List<owned T*>* converts to List<T*>* "so a function that only reads the
 * elements takes the plain type" (04-collections.md).  But the callee's
 * non-owning methods still ran on the owning object: view->Add(b) put a
 * borrowed pointer in a list that deletes it (double free), and
 * view->Clear() deleted the elements while the analyzer saw a borrowing
 * list.  Mutating through the view now throws InvalidOperationException. */
#include <stdio.h>
#include <list.h>
#include <map.h>
#include <set.h>

class Box { int V; Box (int v) { this->V = v; } };

static int sum (List<Box*>* view) {            /* reading is fine */
    int t = 0;
    for (int i = 0; i < view->Count (); i++) t += view->Get (i)->V;
    return t;
}
static void add_view (List<Box*>* view, Box *b) { view->Add (b); }
static void clear_view (List<Box*>* view) { view->Clear (); }
static void map_clear (Map<int, Box*>* m) { m->Clear (); }
static void set_add (Set<Box*>* s, Box *b) { s->Add (b); }

int main () {
    int fails = 0, guarded = 0;
    List<owned Box*> l;
    l.Add (new Box (1));
    l.Add (new Box (2));
    if (sum (&l) != 3) { printf ("FAIL read through view\n"); fails++; }

    Box *b = new Box (3);
    try { add_view (&l, b); } catch (InvalidOperationException e) { guarded++; }
    delete b;
    try { clear_view (&l); } catch (InvalidOperationException e) { guarded++; }
    if (l.Count () != 2) { printf ("FAIL list changed through view\n"); fails++; }

    Map<int, owned Box*> m;
    m.Set (1, new Box (4));
    try { map_clear (&m); } catch (InvalidOperationException e) { guarded++; }

    Set<owned Box*> s;
    Box *c = new Box (5);
    try { set_add (&s, c); } catch (InvalidOperationException e) { guarded++; }
    delete c;

    List<Box*> plain;                           /* a real non-owning list */
    Box *d = new Box (6);
    add_view (&plain, d);
    clear_view (&plain);
    delete d;

    if (guarded != 4) { printf ("FAIL %d of 4 view writes refused\n", guarded); fails++; }
    if (fails == 0) printf ("ok\n");
    return fails;
}
