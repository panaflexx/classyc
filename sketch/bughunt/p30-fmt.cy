#include <stdio.h>
#include <limits.h>
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
int main() {
    long mn = LONG_MIN; unsigned long um = ULONG_MAX; unsigned int ui = 4000000000u;
    check(f"{mn}" == "-9223372036854775808", f"LONG_MIN: {mn}");
    check(f"{um}" == "18446744073709551615", f"ULONG_MAX: {um}");
    check(f"{ui}" == "4000000000", f"unsigned int: {ui}");
    char ch = 'A'; short sh = -3; unsigned char uc = 200;
    check(f"{ch}" == "A" || f"{ch}" == "65", f"char: {ch}");
    check(f"{sh}" == "-3" && f"{uc}" == "200", f"short/uchar: {sh} {uc}");
    double d = 1e300 * 10; double z = -0.0;
    check(f"{d}" == "inf", f"inf: {d}");
    check(f"{0.1 + 0.2}" == "0.3" || f"{0.1 + 0.2}" == "0.30000000000000004", f"double default: {0.1 + 0.2}");
    check(f"{z}" == "-0", f"negative zero: {z}");
    check(f"{1e21}" == "1e+21", f"large double: {1e21}");
    int n = 5;
    check(f"{n:-5d}|" == "5    |" && f"{n:05d}" == "00005", "width flags");
    check(f"100%" == "100%" && f"{n}%" == "5%", "percent sign literal");
    check(f"{n:x} {n:X} {255:o}" == "5 5 377", "hex/oct");
    float fl = 1.1f;
    check(f"{fl}" == "1.1", f"float: {fl}");
    bool b = true;
    check(f"{b}" == "true" || f"{b}" == "1", f"bool: {b}");
    char *cp = "raw"; char *np = NULL;
    check(f"{cp}" == "raw", "char*");
    check(f"[{np}]" == "[null]" || f"[{np}]" == "[]" || f"[{np}]" == "[(null)]", f"null char*: [{np}]");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
