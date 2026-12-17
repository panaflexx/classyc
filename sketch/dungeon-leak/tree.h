#include <stdio.h>
#include "list.h"
class Leaf { String Name; Leaf() { Name = ""; } };
class Tree {
    List<owned Leaf*> Leaves;
    Tree() {}
};
Tree *load(int n);
