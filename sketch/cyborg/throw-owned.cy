/* A prepared exception object is handed to the runtime by `throw`. */
#include <stdio.h>
class MyError : Exception {
    String Where;
    MyError(String m) : base(m) { Where = ""; }
};
void fail(String where) {
    MyError *e = new MyError("boom");
    e.Where = where;
    throw e;
}
void fail_move(String where) {
    MyError *e = new MyError("bang");
    e.Where = where;
    throw move e;
}
int main() {
    int caught = 0;
    try { fail("a"); } catch (MyError e) { if (e.Where == "a") caught++; }
    try { fail_move("b"); } catch (MyError e) { if (e.Where == "b") caught++; }
    printf("%s\n", caught == 2 ? "throw ok" : "FAILED");
    return caught == 2 ? 0 : 1;
}
