#include "tree.h"
Tree *load(int n) {
    Tree *t = new Tree();
    for (int i = 0; i < n; i++) {
        Leaf *l = new Leaf();
        l.Name = f"leaf {i}";
        t.Leaves.Add(move l);
    }
    return t;
}
