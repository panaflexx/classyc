/* oop-4a-func-errors.cy — EXPECTED TO FAIL compilation (7 errors):
 * a function and a method with the wrong signature, a lambda with the wrong
 * parameter count, a non-function value, a Func of another signature, a
 * call with too many arguments, and a call with a wrong argument type.
 *   ./bin/classyc -I include sketch/oop-4a-func-errors.cy -eg
 */
int seven() { return 7; }
class C { int M(String s) { return 1; } };
int main() {
    Func<int(int)> a = seven;
    C *c = new C();
    Func<int(int)> b = c.M;
    Func<int(int)> d = (x, y) => x + y;
    Func<int(int)> e = 5;
    Func<int(int, int)> f2 = 0;
    Func<int(int)> g = f2;
    Func<int(int)> ok = x => x;
    ok(1, 2);
    C cv;
    ok(cv);
    return 0;
}
