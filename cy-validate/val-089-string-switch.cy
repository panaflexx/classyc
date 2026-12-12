/* val-089-string-switch.cy — switch on a String compares text.
 *
 *   The expression is evaluated once.  Case labels are string literals,
 *   compared with c2m_str_equals (a null String matches case "").
 *   default, fall-through, and shared arms work as they do for integers.
 *   Integer switches are unchanged.
 *
 * Run:  ./bin/classyc -g -I include cy-validate/val-089-string-switch.cy -eg
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

static int evals = 0;
String pick(void) {
    evals++;
    return "go";
}

int arm(String s) {
    switch (s) {
    case "no": return 1;
    case "go":
    case "start": return 2;
    case "": return 3;
    default: return 4;
    }
}

int main() {
    printf("=== val-089 String switch ===\n\n");

    String y = (String) "g" + "o";
    check(arm(y) == 2,                "heap \"go\" matches case \"go\"");
    check(arm("go") == 2,             "literal String matches");
    check(arm("start") == 2,          "shared arm case \"start\"");
    check(arm("no") == 1,             "earlier arm");
    check(arm("other") == 4,          "default");
    check(arm("") == 3,               "empty string");

    String n = 0;
    check(arm(n) == 3,                "null String matches case \"\"");

    String ee = (String) "é" + "é";
    int utf = 0;
    switch (ee) {
    case "éé": utf = 1; break;
    default: utf = 2; break;
    }
    check(utf == 1,                   "UTF-8 case");

    int hex = 0;
    switch ((String) "go") {
    case "\x67o": hex = 1; break;
    default: hex = 2; break;
    }
    check(hex == 1,                   "escape in a case label is the same text");

    int ft = 0;
    String a = "a";
    switch (a) {
    case "a": ft += 1;
    case "b": ft += 10; break;
    default: ft = 100; break;
    }
    check(ft == 11,                   "fall-through from \"a\" into \"b\"");

    ft = 0;
    String b = "b";
    switch (b) {
    case "a": ft += 1;
    case "b": ft += 10; break;
    default: ft = 100; break;
    }
    check(ft == 10,                   "\"b\" does not run the \"a\" arm");

    int nomatch = 0;
    switch (y) {
    case "zzz": nomatch = 1; break;
    }
    check(nomatch == 0,               "no match and no default");

    evals = 0;
    int once = 0;
    switch (pick()) {
    case "stop": once = 1; break;
    case "go": once = 2; break;
    default: once = 3; break;
    }
    check(once == 2 && evals == 1,    "switch expression evaluated once");

    int nested = 0;
    int k = 2;
    switch (y) {
    case "go":
        switch (k) {
        case 1: nested = 1; break;
        case 2: nested = 5; break;
        default: nested = 9; break;
        }
        break;
    default: nested = 7; break;
    }
    check(nested == 5,                "nested integer switch");

    /* default first in the source; the compiler still tries every case. */
    int dfirst = 0;
    switch (y) {
    default: dfirst = 1; break;
    case "go": dfirst = 2; break;
    }
    check(dfirst == 2,                "default before the cases");

    int v = 0;
    switch (7) {
    case 1: v = 1; break;
    case 2: v = 2; break;
    case 3: v = 3; break;
    case 4: v = 4; break;
    case 5: v = 5; break;
    case 6: v = 6; break;
    case 7: v = 7; break;
    default: v = -1; break;
    }
    check(v == 7,                     "integer jump-table switch still works");

    v = 0;
    switch (2) {
    case 1: v = 1; break;
    case 2: v = 2; break;
    default: v = 3; break;
    }
    check(v == 2,                     "integer branch-chain switch still works");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
