/* bugs/055: shared by 055-field-dtor-other-file.cy and its builder. */
#include <stdio.h>
#include "list.h"

class Leaf {
    String Name;
    Leaf() { Name = ""; }
};

class Branch {
    List<owned Leaf*> Leaves;
    Branch() {}
};

class Tree {
    String Title;
    List<owned Leaf*> Leaves;
    Branch Trunk;             /* a by-value class field holding an owned list */
    Tree() { Title = ""; }
};

Tree *build_tree(int n);
List<owned Tree*> build_forest(int n);
