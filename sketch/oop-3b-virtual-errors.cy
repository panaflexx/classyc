/* oop-3b-virtual-errors.cy — EXPECTED TO FAIL compilation (12 errors):
 * override without a base virtual, hiding a virtual without override,
 * virtual redeclared in a derived class, overriding a sealed method,
 * sealed on a non-override, overloaded virtual, mismatched override
 * signature, instantiating an abstract class (new and by value), deriving
 * from a sealed class, instantiating an `abstract class` (by value, new).
 *   ./bin/classyc -I include sketch/oop-3b-virtual-errors.cy -eg
 */
class A {
    virtual int F() { return 1; }
    virtual int G() { return 2; }
    abstract int H();
    sealed int K() { return 0; }
    virtual int V(int x) { return x; }
    virtual int V(double x) { return 0; }
};
class B : A {
    override int Nope() { return 0; }
    int F() { return 3; }
    virtual int G() { return 4; }
    sealed override int H() { return 5; }
};
class C : B {
    override int H() { return 6; }
};
class D : A {
    override double F() { return 1.5; }
    override int H() { return 7; }
};
sealed class S { int X; };
class T2 : S { int Y; };
abstract class Abs { int Z; };
int main() {
    Abs ab;
    Abs *abp = new Abs();
    A *a = new A();
    A v;
    D *d = new D();
    return d.F() > 0;
}
