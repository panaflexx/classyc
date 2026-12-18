/* AddOrUpdate must not release an argument returned by its updater.  Merging
 * owning maps transfers their entries; borrowing from a non-owning source is
 * rejected instead of creating two owners. */
#include <stdio.h>
#include "map.h"

class Box {
    int V;
    Box(int v) { V = v; }
};

unowned Box *replacement;
void remember_replacement(Box *p) { replacement = p; }
Box *replace_with_argument(Box *current) {
    (void)current;
    return replacement;
}

int main() {
    int ok = 1;
    {
        auto m = Map<int, owned Box*>();
        m.Set(1, new Box(10));
        Box *v = new Box(20);
        remember_replacement(v);
        m.AddOrUpdate(1, move v, replace_with_argument);
        if (m.Get(1)->V != 20) ok = 0;
        replacement = NULL;
    }
    {
        auto dst = Map<int, owned Box*>();
        auto src = Map<int, owned Box*>();
        src.Set(2, new Box(30));
        dst.Merge(&src);
        if (src.Count() != 0 || dst.Count() != 1 || dst.Get(2)->V != 30) ok = 0;
    }
    {
        auto dst = Map<int, owned Box*>();
        auto src = Map<int, Box*>();
        Box *borrowed = new Box(40);
        src.Set(3, borrowed);
        int rejected = 0;
        try {
            dst.Merge(&src);
        } catch (InvalidOperationException e) {
            rejected = 1;
        }
        if (!rejected || dst.Count() != 0 || src.Count() != 1 || src.Get(3)->V != 40) ok = 0;
        delete borrowed;
    }
    printf("%s\n", ok ? "owned map update/merge ok" : "FAILED");
    return ok ? 0 : 1;
}
