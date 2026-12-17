#include "tree.h"
int main() {
    Tree *t = load(3);
    printf("%d leaves\n", t.Leaves.Count());
    delete t;
    return 0;
}
