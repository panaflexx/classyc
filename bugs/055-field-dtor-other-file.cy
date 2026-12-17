/* CY-FLAGS: -O2 -I bugs/055-support bugs/055-support/build.cy
 * bugs/055: deleting an object built in another file leaked its owned lists.
 * midopt keeps the methods each file reaches.  `delete t` kept Tree's own
 * destructor, but the destructors of Tree's by-value class fields (the
 * `List<owned Leaf*>`, and a field holding another one) were kept only when
 * some other Tree method was live in this file.  Here nothing builds a Tree,
 * so the list destructors were pruned and the destructor gen synthesizes for
 * Tree skipped them: every Leaf and its String stayed alive.  Found by the
 * dungeon example (world.cy builds the Game, main.cy deletes it).  `delete`
 * now keeps the field destructors of the class it deletes.  The memory check
 * the runner turns on is the assertion. */
#include "tree.h"

int main() {
    Tree *t = build_tree(3);
    printf("%s: %d leaves, %d on the trunk\n", (const char *) t.Title, t.Leaves.Count(),
           t.Trunk.Leaves.Count());
    delete t;

    auto forest = build_forest(3);
    int leaves = 0;
    for (Tree *f in forest) leaves += f.Leaves.Count() + f.Trunk.Leaves.Count();
    printf("forest: %d trees, %d leaves\n", forest.Count(), leaves);
    return 0;
}
