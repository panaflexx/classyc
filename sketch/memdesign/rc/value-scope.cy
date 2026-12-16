/* value-scope.cy — class values are destroyed at scope exit on every path. */
#include <stdio.h>
#include "list.h"
class Res {
    String Name;
    Res(String n) { Name = n; printf("  open %s\n", Name); }
    ~Res() { printf("  close %s\n", Name); }
};
class Box { int V; Box(int v) { V = v; } ~Box() { printf("  delete Box %d\n", V); } };

int early(int c) {
    auto a = Res("early-a");
    if (c) return 1;                       /* a closed here */
    auto b = Res("early-b");
    return 0;                              /* b, then a */
}
void loop() {
    for (int i = 0; i < 2; i++) {
        auto r = Res(i == 0 ? "iter0" : "iter1");
        if (i == 1) break;                 /* closed on break too */
    }
}
void thrower() {
    auto t = Res("thrown-through");
    throw new ArgumentException("boom");   /* closed while unwinding */
}
Res make() {
    auto m = Res("returned");
    return m;                              /* moved out: not closed here */
}
int main() {
    printf("early return:\n");   early(1);
    printf("both:\n");           early(0);
    printf("loop + break:\n");   loop();
    printf("throw:\n");
    try { thrower(); } catch (ArgumentException e) { printf("  caught\n"); }
    printf("returned value:\n");
    { auto got = make(); printf("  using %s\n", got.Name); }
    printf("owning list by value:\n");
    { auto l = List<owned Box*>(); l.Add(new Box(1)); l.Add(new Box(2)); }
    printf("end of main\n");
    return 0;
}
