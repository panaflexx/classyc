/* oop-5c-reflect-errors.cy -- Invoke diagnostics (OOP 5c).
 *
 * Run: ./bin/classyc -I include sketch/oop-5c-reflect-errors.cy -eg
 * Expect: exactly 4 errors, one each on lines 18, 19, 20, 21
 */
#include <stdio.h>

struct Pt { int X, Y; };
[[reflect]]
class User { int Age; int Get() { return Age; } };

int main() {
    User *u = new User();
    struct Pt p;
    MethodInfo *m = typeinfo<User>().Method("Get");
    int ok = (int) m.Invoke(u);                      /* fine */
    m.Invoke(u);                                     /* fine: result ignored */
    m.Invoke(u, p);                                  /* a struct by value */
    struct Pt q = (struct Pt) m.Invoke(u);           /* result by value */
    m.Invoke();                                      /* no object */
    int bad = m.Invoke(u);                           /* no cast: no value */
    delete u;
    return 0;
}
