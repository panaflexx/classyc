/* bugs/022-safe-nav-string-receiver.cy
 *
 * `?.` on a String receiver doesn't compile: `s?.length()` is "dereference
 * operator applied to non-pointer in method call".  `?.` lowers to `->`,
 * which a String (a built-in value type, not a class pointer) doesn't take.
 * A null String should give 0, like a null object.
 *
 * Expected output: 2 0.   Found 2026-12-11.
 * Fixed 2026-12-11 (src/parser.c records where each `?.` wrote its `->`;
 * src/check.c makes that `->` a `.` when the receiver is a String.  Also
 * fixed on the way: `?.` inside a lambda or with `??` in a generic class
 * crashed the compiler in midopt, which read the parser's marker in attr).
 */
#include <stdio.h>

int main() {
    String t = "xy";
    String none = 0;
    long a = t?.length(), b = none?.length();
    printf("%ld %ld\n", a, b);
    return a == 2 && b == 0 ? 0 : 1;
}
