/* bugs/047-json-int-precision.cy
 *
 * The JSON parser reads every number as a double, so an integer above
 * 2^53 loses its low bits: json(r) writes {"Big":9007199254740993}
 * exactly, but binding it back gives 9007199254740992, and a dict reads
 * -9223372036854775807 as -9223372036854775808.  A round trip of a long
 * field through json() changes it.  (bugs/038 made casts honour the dict's
 * int64 tag; the parser never produces that tag for a number literal.)
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (include/dict.h, dict_parse_number_ex): an integer
 * literal that fits int64_t is parsed with strtoll into the int64 slot;
 * fractions, exponents and out-of-range integers stay doubles.
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class R { long Big; };

int main() {
    R r;
    r.Big = 9007199254740993;
    String js = json(r);
    check(js == "{\"Big\":9007199254740993}", f"serialized exactly: {js}");
    R b = (R) json(js);
    check(b.Big == 9007199254740993, f"bind round trip: {b.Big}");
    dict d = json("{\"Neg\": -9223372036854775807, \"Max\": 9223372036854775807}");
    check((long) d.Neg == -9223372036854775807, f"dict long min+1: {(long) d.Neg}");
    check((long) d.Max == 9223372036854775807, f"dict long max: {(long) d.Max}");
    dict f = json("{\"F\": 1.5, \"E\": 2e3}");
    check((double) f.F == 1.5 && (double) f.E == 2000.0, "fractions and exponents stay doubles");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
