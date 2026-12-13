/* bugs/048-json-surrogate-pairs.cy
 *
 * A JSON \u escape outside the Basic Multilingual Plane is a UTF-16
 * surrogate pair ("\ud83d\ude00" is U+1F600).  The parser encodes each
 * half separately as a 3-byte sequence (ed a0 bd ed b8 80, CESU-8), which
 * isn't valid UTF-8: it prints as garbage and doesn't equal "😀".  The pair
 * should become one 4-byte sequence (f0 9f 98 80); a lone surrogate should
 * become U+FFFD (or be a parse error).
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (include/dict.h, dict_parse_json_string): a high
 * surrogate followed by a low one decodes to one 4-byte sequence; a lone
 * half becomes U+FFFD.
 */
#include <stdio.h>
#include <string.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

int main() {
    dict u = json("{\"e\": \"\\ud83d\\ude00\", \"b\": \"\\u00e9\", \"lone\": \"a\\ud800b\"}");
    check(strcmp((char *) u.b, "é") == 0, "BMP escape");
    check(strcmp((char *) u.e, "😀") == 0, "surrogate pair is one code point");
    const char *l = (char *) u.lone;
    check(strcmp(l, "a\357\277\275b") == 0, "lone surrogate is U+FFFD");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
