#include <stdio.h>
#include <malloc.h>
long heap() { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }
class Boom { String Name; long Pad[100]; Boom(int i) { Name = f"boom{i}"; throw new RuntimeException("no"); } };
class Holder { String A; Holder() { A = "x"; } };
int main() {
    for (int i = 0; i < 10; i++) try { unowned Boom *b = new Boom(i); } catch (Exception e) { }
    long h0 = heap();
    for (int i = 0; i < 1000; i++) try { unowned Boom *b = new Boom(i); } catch (Exception e) { }
    printf("throwing ctor: %ld bytes per round\n", (heap() - h0) / 1000);

    String kept = 0;
    try { throw new KeyException("message " + 42); }
    catch (KeyException e) { kept = e.Message; }
    printf("kept after handler: %s\n", kept);
    return 0;
}
