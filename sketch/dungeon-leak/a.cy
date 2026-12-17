#include <stdio.h>
#include "list.h"
class Leaf { String Name; Leaf() { Name = ""; } };
class Tree {
    List<owned Leaf*> Leaves;
    String Title;
    Tree() { Title = ""; }
};
class BadError : Exception { BadError(String m) : base(m) {} };
static Tree *load(int n) {
    Tree *t = new Tree();
    try {
        t.Title = f"tree {n}";
        for (int i = 0; i < n; i++) {
            Leaf *l = new Leaf();
            l.Name = f"leaf {i}";
            t.Leaves.Add(move l);
        }
    } catch (Exception e) {
        delete t;
        throw;
    }
    return t;
}
int main() {
    Tree *t = null;
    try {
        t = load(3);
    } catch (BadError e) {
        return 1;
    }
    defer delete t;
    printf("%d leaves\n", t.Leaves.Count());
    return 0;
}
