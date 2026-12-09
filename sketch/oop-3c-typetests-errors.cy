/* oop-3c-typetests-errors.cy — EXPECTED TO FAIL compilation (7 errors):
 * is / as between unrelated classes, a downcast test on a class without
 * virtual methods (no run-time type), and a non-class operand; for an
 * interface: a class with no run-time type that isn't one, a hierarchy
 * where nothing is one (is and as), and a non-class operand.
 *   ./bin/classyc -I include sketch/oop-3c-typetests-errors.cy -eg
 */
class A { virtual int F() { return 1; } };
interface Sized { int Size(); }
class B { int b; };
class P { int p; };
class Q : P { int q; };
int main() {
    A *a = new A();
    P *p = new Q();
    int n = 3;
    int x = a is B;
    Q *q = p as Q;
    int y = n is A;
    int i1 = p is Sized;
    int i2 = a is Sized;
    Ref<Sized> rs = a as Sized;
    int i3 = n is Sized;
    return x + y + (q != 0) + i1 + i2 + i3 + (rs.data != 0);
}
