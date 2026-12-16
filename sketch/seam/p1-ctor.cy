#include <stdio.h>
class Base {
    String Tag;
    Base() { Tag = "base"; printf("Base() sees Kind=%s\n", Kind()); }
    virtual String Kind() { return "Base"; }
    virtual ~Base() { printf("~Base\n"); }
};
class Derived : Base {
    String Extra = "init";
    Derived() : base() { printf("Derived() Extra=%s\n", Extra); }
    override String Kind() { return "Derived(Extra=" + (Extra == 0 ? (String)"null" : Extra) + ")"; }
    ~Derived() { printf("~Derived\n"); }
};
class Boom : Base {
    Boom() : base() { throw new RuntimeException("ctor failed"); }
    ~Boom() { printf("~Boom (should not run)\n"); }
};
int main() {
    Base *b = new Derived();
    delete b;
    try { Base *x = new Boom(); printf("got %p\n", x); }
    catch (RuntimeException e) { printf("caught: %s\n", e.Message); }
    Derived d = Derived();
    printf("stack Derived: %s\n", d.Kind());
    return 0;
}
