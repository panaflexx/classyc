/* Test 185: Compound literal of a class that owns a String, with an unknown
   field designator (errors expected): "unknown field Bogus in initializer"
   twice.  The compiler used to crash (SIGSEGV in gen's process_init_field_designator) because
   the copy wrapped around the literal skipped its initializer check. */
#include <stdio.h>
class User { String Name; int Age; };
int main() {
    User a = (User) { .Bogus = 9 };
    User b;
    b = (User) { "Bogus": 1 };
    printf("%d %d\n", a.Age, b.Age);
    return 0;
}
