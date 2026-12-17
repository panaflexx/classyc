#include <stdio.h>
#include "list.h"
class Leaf { String Name; Leaf() { Name = ""; } };
class Tree {
    List<owned Leaf*> Leaves;
    Tree() {}
};
Tree *load(int n);
Tree *load(int n) {
    Tree *t = new Tree();
    for (int i = 0; i < n; i++) {
        Leaf *l = new Leaf();
        l.Name = f"leaf {i}";
        t.Leaves.Add(move l);
    }
    return t;
}
int main() {
    Tree *t = load(3);
    printf("%d leaves\n", t.Leaves.Count());
    delete t;
    return 0;
}
