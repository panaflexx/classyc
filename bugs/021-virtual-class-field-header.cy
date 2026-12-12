/* bugs/021-virtual-class-field-header.cy
 *
 * A by-value field whose class has virtual methods never gets its type
 * header: the enclosing object's constructor doesn't construct the field,
 * so the header stays 0 and a virtual call through it dereferences null
 * (SIGSEGV at 0x38), on the stack and with `new`.  A local of the same
 * class (`Base b = Base ();`) works.
 *
 * Expected output: fields Base Leaf.   Found 2026-12-11.
 * Fixed 2026-12-11 (src/parser.c + src/check.c: every constructor default-
 * constructs a by-value member with no initializer when the member's class
 * has virtual methods, or has such a member itself; other members stay
 * zero-filled as before).
 */
#include <stdio.h>
#include <string.h>

class Base { int X; virtual String Kind() { return "Base"; } };
class Leaf : Base { override String Kind() { return "Leaf"; } };
class Holder { Base B; Leaf L; Holder() { } };

int main() {
    Holder h = Holder();
    printf("fields %s %s\n", h.B.Kind(), h.L.Kind());
    return strcmp(h.B.Kind(), "Base") == 0 && strcmp(h.L.Kind(), "Leaf") == 0 ? 0 : 1;
}
