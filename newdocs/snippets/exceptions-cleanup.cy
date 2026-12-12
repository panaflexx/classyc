/* What runs while a throw unwinds: every defer, owned bindings and the
   destructors of stack values, last registered first; and a throwing
   constructor's memory is freed. */
#include <stdio.h>
#include <malloc.h>

long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }
class Res { String Tag; Res(String t) { Tag = t; } ~Res() { printf("  ~Res %s\n", Tag); } };
class Boom { long Pad[64]; Boom() { throw new RuntimeException("ctor failed"); } };

void work() {
    Res *heaped = new Res("defer delete");
    defer delete heaped;                       /* runs across the throw */
    owned auto o = new Res("owned");           /* runs across the throw */
    defer printf("  plain defer\n");           /* runs across the throw */
    Res onstack = Res("stack value");          /* so does its destructor */
    throw new RuntimeException("boom");
}

int main() {
    printf("unwinding work():\n");
    try { work(); } catch (Exception e) { printf("  caught %s\n", e.Message); }

    printf("a throwing constructor:\n");
    try { unowned Boom *b = new Boom(); } catch (Exception e) { }
    long before = heap();
    for (int i = 0; i < 100; i++) try { unowned Boom *b = new Boom(); } catch (Exception e) { }
    long per = (heap() - before) / 100;
    printf("  the object leaks: %s\n", per > (long) sizeof(Boom) / 2 ? "yes" : "no");
    return 0;
}
