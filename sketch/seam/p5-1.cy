#include <stdio.h>
class Boom { String Name; Boom(int i) { Name = f"boom{i}"; throw new RuntimeException("no"); } };
int main() {
#if 1 == 1
    try { unowned Boom *b = new Boom(1); } catch (Exception e) { }
#endif
    String kept = 0;
#if 1 == 3
    try { throw new KeyException(f"message {42}"); }
#else
    try { throw new KeyException("message " + 42); }
#endif
    catch (KeyException e) { kept = e.Message; }
    printf("v1 kept: '%s'\n", kept);
    return 0;
}
