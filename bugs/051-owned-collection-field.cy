/* bugs/051: a by-value List<owned T*> / Map<K, owned V*> / Set<owned T*>
 * class field didn't delete its elements when the containing object was
 * deleted.  The containers set their "owns elements" flag in their
 * constructors, and a class field is zero-initialized, not constructed, so
 * the flag stayed 0.  The release paths now also consult __owns(n), which
 * the compiler resolves from the `owned` in the instantiation.  Found when
 * cyborg kept its dependency projects in a List<owned Project*> field.
 *
 * Worse, a zeroed Map / Set grew its storage with `capacity *= 2` from 0,
 * so the first insert wrote past zero-sized blocks (heap overflow) and
 * hashed with an all-zero key.  They now set up storage on first insert.
 * CY_MEM_STATS=check fails this file if anything is left alive. */
#include <stdio.h>
#include "list.h"
#include "map.h"
#include "set.h"

class Node {
    String Name;
    List<owned Node*> Kids;
    Map<String, owned Node*> ByName;
    Node(String n) { Name = n; }
};

class Bag {
    Set<owned Node*> Items;
    Map<owned Node*, int> Counts;
};

class Untouched {
    List<String> L;
    Map<String, int> M;
    Set<String> S;
};

int main() {
    Node *root = new Node("root");
    Node *a = new Node("a");
    a.Kids.Add(new Node("a1"));               /* nested: freed through a */
    root.Kids.Add(move a);
    root.ByName.Set("b", new Node("b"));
    Node *c = new Node("c");
    root.Kids.Add(move c);
    root.Kids.RemoveAt(1);                    /* removing deletes it too */
    int kids = root.Kids.Count();
    delete root;

    Bag *bag = new Bag();
    bag.Items.Add(new Node("s"));
    bag.Counts.Set(new Node("k"), 3);
    int n = bag.Items.Count() + bag.Counts.Count();
    delete bag;

    /* never-used fields: reads, removes and clears on zeroed storage */
    Untouched *u = new Untouched();
    int empty_ok = u.L.Count() == 0 && u.M.Count() == 0 && !u.M.ContainsKey("x")
        && u.M.GetOr("x", 7) == 7 && !u.S.Contains("x");
    u.M.Remove("x");
    u.S.Remove("x");
    u.M.Clear();
    u.S.Clear();
    for (auto k, v in u.M) empty_ok = 0;
    for (String e in u.S) empty_ok = 0;
    /* growth from zero, well past the first allocation */
    for (int i = 0; i < 100; i++) {
        u.M.Set(f"k{i}", i);
        u.S.Add(f"s{i}");
    }
    int grew = u.M.Count() == 100 && u.S.Count() == 100 && u.M.GetOr("k57", -1) == 57 && u.S.Contains("s99");
    delete u;

    bool ok = kids == 1 && n == 2 && empty_ok && grew;
    printf("%s\n", ok ? "owned fields ok" : "FAILED");
    return ok ? 0 : 1;
}
