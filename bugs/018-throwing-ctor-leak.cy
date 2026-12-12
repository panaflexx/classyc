/* bugs/018-throwing-ctor-leak.cy
 *
 * When a constructor throws, the object `new` allocated is never freed.
 * (C# and C++ both release it.)  Each round below leaks about
 * sizeof(Boom) bytes.
 *
 * Expected output: leaked 0 bytes per new.   Found 2026-12-11.
 * Fixed 2026-12-11 (src/gen.c: `new` pushes free (obj) on the exception-path
 * defer stack before the constructor and discards it after; a throw runs it).
 */
#include <stdio.h>
#include <malloc.h>

long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

class Boom { long Pad[64]; Boom() { throw new RuntimeException("ctor failed"); } };

int main() {
    for (int i = 0; i < 10; i++) try { unowned Boom *b = new Boom(); } catch (Exception e) { }
    long before = heap();
    for (int i = 0; i < 100; i++) try { unowned Boom *b = new Boom(); } catch (Exception e) { }
    long per = (heap() - before) / 100;
    printf("leaked %ld bytes per new (want 0; sizeof(Boom) = %zu)\n", per, sizeof(Boom));
    return per < (long) sizeof(Boom) / 2 ? 0 : 1;
}
