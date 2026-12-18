/* 067: owning collections that deleted or leaked an element.
 *
 * - l.Set (i, l.Get (i)) on a List<owned T*> deleted the element and
 *   stored the dangling pointer back (a double free at ~List).
 * - Map<K, owned V*>::TryAdd on a present key returned without releasing
 *   the value it had taken (a leak); GetOrAdd / AddOrUpdate weren't marked
 *   as taking ownership at all.
 * - AddRange / Concat / InsertRange copied pointers between owning lists,
 *   so both deleted the same objects; they now move them (OTHER empties).
 * - `throw;` after a nested try/catch inside the handler reported the inner
 *   exception's freed message and line. */
#include <stdio.h>
#include <string.h>
#include <list.h>
#include <map.h>

static int dtors = 0;
class Box { int V; Box (int v) { this->V = v; } ~Box () { dtors++; } };
class AErr : Exception { AErr (String m) : base (m) { } };
class BErr : Exception { BErr (String m) : base (m) { } };

static int fails = 0;
static void expect (int got, int want, const char *what) {
    if (got != want) { printf ("FAIL %s: got %d, want %d\n", what, got, want); fails++; }
}

static void inner () { throw new BErr (f"inner-{2}-a-longer-message"); }

int main () {
    {
        List<owned Box*> l;
        l.Add (new Box (1));
        l.Set (0, l.Get (0));
        expect (dtors, 0, "Set of the element already there deletes nothing");
        expect (l.Get (0)->V, 1, "element still readable");
    }
    expect (dtors, 1, "~List deletes it once");

    dtors = 0;
    {
        Map<int, owned Box*> m;
        m.TryAdd (1, new Box (1));
        bool added = m.TryAdd (1, new Box (2));
        expect (added ? 1 : 0, 0, "TryAdd on a present key");
        expect (dtors, 1, "TryAdd releases the value it didn't insert");
        Box *got = m.GetOrAdd (1, new Box (3));
        expect (got->V, 1, "GetOrAdd returns the present value");
        expect (dtors, 2, "GetOrAdd releases the unused fallback");
    }
    expect (dtors, 3, "~Map deletes the stored value once");

    dtors = 0;
    {
        List<owned Box*> a;
        List<owned Box*> b;
        a.Add (new Box (1));
        a.Add (new Box (2));
        b.AddRange (&a);
        expect (a.Count (), 0, "AddRange moves out of an owning list");
        expect (b.Count (), 2, "AddRange moved both");
        a.Add (new Box (3));
        b.InsertRange (0, &a);
        expect (b.Get (0)->V, 3, "InsertRange moved to the front");
        expect (a.Count (), 0, "InsertRange empties the source");
    }
    expect (dtors, 3, "each element deleted once");

    try {
        try {
            throw new AErr (f"outer-{1}");
        } catch (AErr e) {
            try { inner (); } catch (BErr e2) { }
            String junk = f"JUNKJUNKJUNKJUNKJUNKJUNKJUNK{3}";
            throw;
        }
    } catch (AErr e) {
        if (strcmp ((const char *) e.Message, "outer-1") != 0) {
            printf ("FAIL rethrown message \"%s\"\n", (const char *) e.Message); fails++;
        }
    }

    if (fails == 0) printf ("ok\n");
    return fails;
}
