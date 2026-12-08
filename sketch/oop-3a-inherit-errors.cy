/* oop-3a-inherit-errors.cy — EXPECTED TO FAIL compilation: unknown base,
 * base () without a base class, base without a zero-argument constructor,
 * slicing a derived value into a base value, downcast without a cast (6 errors).
 *   ./bin/classyc -I include sketch/oop-3a-inherit-errors.cy -eg
 */
class A { int a; A(int x) { a = x; } };
class B : Missing { int b; };
class C { int c; C() : base() { c = 1; } };
class D : A { int d; };
class E : A { int e; E() { e = 1; } };
class F : A { int f; F() : base(1) { f = 2; } };
int main() {
    F f;
    A a = f;
    A *pa = &f;
    F *pf = pa;
    return 0;
}
