#include <stdio.h>
class Boom { String Name; Boom(int i) { Name = f"boom{i}"; throw new RuntimeException("no"); } };
int main() {
#if 2 == 1
    try { unowned Boom *b = new Boom(1); } catch (Exception e) { }
#endif
    String kept = 0;
#if 2 == 3
    try { throw new KeyException(f"message {42}"); }
#else
    try { throw new KeyException("message " + 42); }
#endif
    catch (KeyException e) { kept = e.Message; }
    printf("v2 kept: '%s'\n", kept);
    return 0;
}
