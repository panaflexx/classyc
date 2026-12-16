#include <stdio.h>
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

int classify(String s) {
    switch (s) {
    case "a": return 1;
    case "b":
    case "bb": return 2;
    case "": return 3;
    default: return 0;
    case "z": return 26;
    }
}
int fall(String s) {
    int r = 0;
    switch (s) { case "x": r += 1; case "y": r += 10; break; default: r = -1; }
    return r;
}
int main() {
    check(classify("a") == 1, "a");
    check(classify("bb") == 2, "bb shares case");
    check(classify("") == 3, "empty string case");
    check(classify("z") == 26, "case after default");
    check(classify("q") == 0, "default");
    String built = (String) "b" + "b";
    check(classify(built) == 2, "built string matches");
    check(fall("x") == 11, "fallthrough");
    check(fall("y") == 10, "y");
    check(fall("w") == -1, "default after fallthrough");
    String? ns;
    check(classify(ns ?? "a") == 1, "?? into switch");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
