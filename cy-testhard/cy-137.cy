/* Test 137: Conditional moves across branches, then reassignment */
#include <stdio.h>
class Handle { int Fd; Handle(int f) { Fd = f; } ~Handle() { printf("close %d\n", Fd); } };
int pick(int argc) {
    Handle h = Handle(argc);
    Handle k = Handle(100);
    if (argc > 5) { Handle a = move h; } else if (argc > 3) { Handle b = move k; }
    switch (argc) { case 1: { Handle c = move h; break; } default: break; }
    h = Handle(7);
    return h.Fd + k.Fd;
}
int main(int argc, char **argv) {
    printf("%d\n", pick(argc));
    return 0;
}
