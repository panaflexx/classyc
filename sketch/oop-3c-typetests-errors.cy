/* oop-3c-typetests-errors.cy — EXPECTED TO FAIL compilation (3 errors):
 * is / as between unrelated classes, a downcast test on a class without
 * virtual methods (no run-time type), and a non-class operand.
 *   ./bin/classyc -I include sketch/oop-3c-typetests-errors.cy -eg
 */
class A { virtual int F() { return 1; } };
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
    return x + y + (q != 0);
}
