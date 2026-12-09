/* Test 162: Move-only class values in collections (Handle with dtor) */
#include <stdio.h>
#include "list.h"
int closed = 0;
class Handle { int Fd; Handle(int f) { Fd = f; } ~Handle() { closed++; } };
int main() {
    {
        auto hs = List<Handle>();
        for (int i = 0; i < 10; i++) { Handle h = Handle(i); hs.Add(move h); }
        Handle extra = Handle(99);
        hs.Add(move extra);
        printf("count=%d closed=%d\n", (int) hs.Count(), closed);
    }
    printf("closed=%d\n", closed);
    return 0;
}
