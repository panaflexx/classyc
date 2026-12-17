/* bugs/055: the objects are made here; the test only deletes them. */
#include "tree.h"

Tree *build_tree(int n) {
    Tree *t = new Tree();
    t.Title = f"tree of {n}";
    for (int i = 0; i < n; i++) {
        Leaf *l = new Leaf();
        l.Name = f"leaf {i}";
        t.Leaves.Add(move l);
        Leaf *b = new Leaf();
        b.Name = f"branch leaf {i}";
        t.Trunk.Leaves.Add(move b);
    }
    return t;
}

List<owned Tree*> build_forest(int n) {
    auto out = List<owned Tree*>();
    for (int i = 0; i < n; i++) out.Add(build_tree(i + 1));
    return out;
}
