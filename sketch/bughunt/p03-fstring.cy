#include <stdio.h>
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class P { int X; String ToString() { return f"P{X}"; } };
int ncall = 0;
int f1() { ncall++; return 5; }
int main() {
    int n = 42; double x = 1.5; String s = "hey";
    check(f"{n}" == "42", "int");
    check(f"{{}}" == "{}", "escaped braces");
    check(f"{n:5d}|" == "   42|", "width");
    check(f"{x:.3f}" == "1.500", "precision");
    String bang = "!", bg = "big", sm = "small";
    check(f"{s + bang}" == "hey!", "string concat expression inside braces");
    check(f"{n > 40 ? bg : sm}" == "big", "ternary with strings");
    ncall = 0;
    String r = f"{f1()}-{f1()}";
    check(r == "5-5" && ncall == 2, "each call once");
    String long_s = "";
    for (int i = 0; i < 200; i++) long_s = f"{long_s}{i % 10}";
    check(long_s.Length() == 200, "f-string growth in loop");
    P p; p.X = 3;
    check(f"[{p}]" == "[P3]", "ToString class value");
    check(f"[{p:5s}]" == "[   P3]", "ToString with width");
    String empty = "";
    check(f"<{empty}>" == "<>", "empty string interp");
    char c = 'z';
    check(f"{c}" == "z", f"char interp gives {c}");
    bool bb = true;
    check(f"{bb}" == "true", f"bool interp gives {bb}");
    long big = -9223372036854775807 - 1;
    check(f"{big}" == "-9223372036854775808", "long min");
    unsigned u = 4294967295;
    check(f"{u}" == "4294967295", f"unsigned max gives {u}");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
