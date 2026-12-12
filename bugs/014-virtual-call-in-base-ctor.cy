/* bugs/014-virtual-call-in-base-ctor.cy
 *
 * A virtual call inside a base constructor runs the BASE method, not the
 * override.  README-OOP.md ("Construction and destruction") says the type
 * header is set to the final type before any constructor body runs (C#'s
 * rule), so Base() calling Kind() should reach Derived.Kind.  -fno-devirt
 * doesn't change it, so it isn't devirtualization.
 *
 * Expected output: ctor saw Derived.   Found 2026-12-11.
 * Fixed 2026-12-11 (src/parser.c: every constructor stores its type header
 * first, before the base constructor, and only while the header is still 0;
 * the object is zero-filled, so the most-derived constructor's store wins).
 */
#include <stdio.h>
#include <string.h>

char seen[16];

class Base {
    Base() { strcpy(seen, Kind()); }
    virtual String Kind() { return "Base"; }
};
class Derived : Base {
    Derived() : base() { }
    override String Kind() { return "Derived"; }
};

int main() {
    Base *b = new Derived();
    printf("ctor saw %s (want Derived), after construction %s\n", seen, b.Kind());
    delete b;
    return strcmp(seen, "Derived") == 0 ? 0 : 1;
}
