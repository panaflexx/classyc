/* bugs/020-compare-after-delete.cy
 *
 * After `delete q;`, comparing the pointer (`q == 0`) is reported as an
 * error: "use-after-free: `q` was released earlier on this path".  Comparing
 * doesn't dereference, and `delete` sets q to null, so this is a false
 * positive.  Workaround: `unowned`.
 *
 * Expected output: q is null.   Found 2026-12-11.
 * Fixed 2026-12-11 (src/ownership.c: the operand of `p == 0`, `p != 0` or `!p`
 * skips the released / moved check; a dereference is still an error, see
 * cy-validate/diag/use-after-free.cy).
 */
#include <stdio.h>

class Res { int Fd; };

int main() {
    Res *q = new Res();
    delete q;
    printf("q is %s\n", q == 0 ? "null" : "set");
    return q == 0 ? 0 : 1;
}
