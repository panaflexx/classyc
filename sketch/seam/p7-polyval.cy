#include <stdio.h>
class Base { String Tag; virtual String Kind() { return "Base"; } virtual ~Base() { } };
class Derived : Base { int X; override String Kind() { return "Derived"; } };
String kind_of(Base *b) { return b.Kind(); }
int main() {
    Derived d = Derived();
    d.Tag = "t";
    Derived e = d;                       /* copy a polymorphic value */
    printf("copy kind: %s, via Base*: %s\n", e.Kind(), kind_of(&e));
#ifdef SLICE
    Base b = d;
#endif
    return 0;
}
