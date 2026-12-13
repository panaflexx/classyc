/* bugs/038-dict-number-cast-bitpuns.cy
 *
 * Casting a JSON / dict numeric leaf to double when it holds an integer
 * value (`{"n": 42}` or `{"f": 1.5e2}`, which the JSON parser stores as
 * DICT_INT64) bit-puns the int64 bits into a subnormal IEEE-754 double
 * (42 -> 2.075e-322, 150 -> 7.41e-322) instead of converting int64 -> double.
 * Conversely, casting a fractional dict number (`{"g": 2.5}`, stored as
 * DICT_NUMBER) to int returns 0 instead of 2.  JSON has one number type, so
 * reading `{"price": 10}` vs `{"price": 10.5}` as `(double) d.price` corrupts
 * every whole-number value.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (src/gen.c: tag-aware gen_dict_unwrap_double /
 * gen_dict_unwrap_int convert DICT_INT64 <-> DICT_NUMBER instead of
 * bit-punning offset 8, used across casts, unwraps, and JSON binding).
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

int main(void) {
    dict d = json("{\"n\": 42, \"f\": 1.5e2, \"g\": 2.5}");
    double dn = (double) d.n;
    double df = (double) d.f;
    double dg = (double) d.g;
    int ig = (int) d.g;
    printf("  (double) n=%g  f=%g  g=%g   (int) g=%d\n", dn, df, dg, ig);

    check(dn == 42.0, "(double) on JSON integer 42 yields 42.0");
    check(df == 150.0, "(double) on JSON scientific integer 1.5e2 yields 150.0");
    check(dg == 2.5, "(double) on JSON float 2.5 yields 2.5");
    check(ig == 2, "(int) on JSON float 2.5 yields 2");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
