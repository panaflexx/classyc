/* An uncaught exception prints its type, message, throw site and the stack. */
// FLAGS: -g
// EXIT: 1
#include <stdio.h>
class Loader {
    int Load(String path) { if (path.Empty()) throw new IOException("no path"); return 1; }
};
int run(Loader *l) { return l.Load(""); }
int main() {
    Loader l;
    return run(&l);
}
