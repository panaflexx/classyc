#include <stdio.h>
class Base { Base() { printf("ctor: %s\n", Kind()); } virtual String Kind() { return "Base"; } void Show() { printf("method: %s\n", Kind()); } };
class Derived : Base { Derived() : base() { } override String Kind() { return "Derived"; } };
int main() { Base *b = new Derived(); b.Show(); printf("direct: %s\n", b.Kind()); delete b; return 0; }
