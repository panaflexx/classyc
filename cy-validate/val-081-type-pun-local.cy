/* val-081-type-pun-local.cy — a local read and written through a pointer
 * of another type.
 *
 *   libvorbis's unitnorm: `uint32_t *ix = (uint32_t *) &x;` on a float
 *   parameter.  The generator turned `*ix` into the float register itself
 *   and emitted an integer AND on it, which aborted the aarch64 back end
 *   (out_insn).  A pointer is now replaced by its register only when every
 *   access through it uses the register's own type.
 *
 * Run: ./bin/classyc -I include cy-validate/val-081-type-pun-local.cy -eg
 *      (oggenc at -O3 is the larger regression: TEST/oggenc)
 * @expect: exit 0
 */
#include <stdio.h>
#include <stdint.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

static float unitnorm(float x) {
    uint32_t *ix = (uint32_t *) &x;
    *ix = (*ix & 0x80000000UL) | (0x3f800000UL);
    return x;
}

static double dbits(double d) {
    uint64_t *u = (uint64_t *) &d;
    *u ^= 0x8000000000000000ULL;   /* flip the sign bit */
    return d;
}

int main() {
    check(unitnorm(-3.5f) == -1.0f, "a float's sign kept through a uint32_t pointer");
    check(unitnorm(2.0f) == 1.0f, "a float's exponent set through a uint32_t pointer");
    check(dbits(2.5) == -2.5, "a double's sign flipped through a uint64_t pointer");
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
