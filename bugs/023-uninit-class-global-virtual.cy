/* bugs/023-uninit-class-global-virtual.cy
 *
 * A class-value global declared without an initializer (`Base g;`) is never
 * constructed, so it has no type header and its first virtual call
 * dereferences null (SIGSEGV at 0x38).  A local `Base b;` runs the implicit
 * constructor and works.
 *
 * Expected output: Base Leaf.   Found 2026-12-11.
 * Fixed 2026-12-11 (src/check.c: a global or static class value with no
 * initializer gets a static one that sets its type headers).  A default
 * constructor, when the class has one, also runs at the start of main.
 */
#include <stdio.h>
#include <string.h>

class Base { int X; virtual String Kind() { return "Base"; } };
class Leaf : Base { override String Kind() { return "Leaf"; } };

Base g;
Leaf h;

String via(Base *p) { return p.Kind(); }

int main() {
    printf("%s %s\n", via(&g), via(&h));
    return strcmp(via(&g), "Base") == 0 && strcmp(via(&h), "Leaf") == 0 ? 0 : 1;
}
