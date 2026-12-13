/* bugs/049-adjacent-literal-escape.cy
 *
 * Adjacent string literals are joined before their escape sequences are
 * processed, so a hex escape at the end of one literal runs on into the
 * next: "\xbd" "b" is read as "\xbdb" (warning "too big hexadecimal char
 * 0xbdb") and gives one wrong byte instead of bd 62.  C processes escapes
 * in each literal first (translation phase 5) and only then concatenates
 * (phase 6); the usual idiom "\x1b" "[0m" depends on it.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (src/preprocessor.c, pre_out): when joining, a leading
 * hex digit after an open-ended escape is respelled as a closed octal one.
 */
#include <stdio.h>
#include <string.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

int main() {
    const char *a = "\xbd" "b";
    check(strlen(a) == 2 && (unsigned char) a[0] == 0xbd && a[1] == 'b', "hex escape stops at the literal's end");
    const char *esc = "\x1b" "[0m";
    check(strlen(esc) == 4 && esc[0] == 27 && esc[1] == '[', "ANSI idiom");
    const char *oct = "\1" "23";
    check(strlen(oct) == 3 && oct[0] == 1 && oct[1] == '2', "octal escape stops at the literal's end");
    String s = "\x41" "B";
    check(s == "AB", "String literal too");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
