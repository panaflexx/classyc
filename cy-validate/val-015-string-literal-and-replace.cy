/* val-015-string-literal-and-replace.cy — validates three ergonomics fixes:
 *
 *   B1 — built-in String methods called directly on a string LITERAL receiver
 *        ("abc".lower(), "x".equals(y), ...) without a ((String)..) cast.
 *   A2 — search-and-replace via the 2-arg overload replace(needle, repl),
 *        alongside the original positional replace(pos, len, repl).
 *   B4 — List<T>.Map(fn) fluent transform (chains with Filter).
 *
 * Each is a self-checking assertion; exit code == number of failures.
 *
 * Run:  ./bin/classyc -g -I include cy-validate/val-015-string-literal-and-replace.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

int dbl(int x) { return x * 2; }

int main() {
    printf("=== val-015 string-literal methods + replace + List.Map ===\n\n");

    /* ── B1: instance methods directly on string literals ──────────────── */
    check(strcmp((char*)"MiXeD".Upper(), "MIXED") == 0, "literal.Upper()");
    check(strcmp((char*)"MiXeD".Lower(), "mixed") == 0, "literal.Lower()");
    check("abc".Equals("abc") == 1,                     "literal.Equals() true");
    check("abc".Equals("abd") == 0,                     "literal.Equals() false");
    check("hello world".Contains("wor") == 1,           "literal.Contains()");
    check("file.pdf".StartsWith("file") == 1,          "literal.StartsWith()");
    check("file.pdf".EndsWith(".pdf") == 1,            "literal.EndsWith()");
    check("héllo".Length() == 5,                        "literal.Length() counts code points");
    check("abcdef".IndexOf("cd") == 2,                  "literal.IndexOf() index");
    check("abcdef".LastIndexOf("c") == 2,              "literal.LastIndexOf()");
    check(strcmp((char*)"abcdef".Substr(1, 3), "bcd") == 0, "literal.Substr()");
    check(strcmp((char*)"  pad  ".Trim(), "pad") == 0,  "literal.Trim()");

    /* static String.Copy(...) keyword receiver still works */
    check(strcmp((char*)String.Copy("xyz", 3), "xyz") == 0, "String.Copy() static still works");

    /* ── A2: 2-arg search-and-replace ──────────────────────────────────── */
    String path = "report.pdf";
    path = path.Replace(".pdf", ".txt");
    check(strcmp((char*)path, "report.txt") == 0,       "Replace(needle,repl) single match");
    check(strcmp((char*)"a-b-c-d".Replace("-", "_"), "a_b_c_d") == 0,
          "Replace(needle,repl) multiple matches");
    check(strcmp((char*)"x x x".Replace("x", "[X]"), "[X] [X] [X]") == 0,
          "Replace(needle,repl) replacement longer than needle");
    check(strcmp((char*)"a,b,c".Replace(",", ""), "abc") == 0,
          "Replace(needle,'') deletes");
    check(strcmp((char*)"abc".Replace("z", "Q"), "abc") == 0,
          "Replace(needle,repl) needle absent -> unchanged");

    /* positional 3-arg Replace must still behave as before */
    String p = "abcdef";
    check(strcmp((char*)p.Replace(0, 3, "XYZ"), "XYZdef") == 0,
          "positional Replace(pos,len,repl) preserved");

    /* ── B4: List<T>.Map (chains with Filter; both return by value) ──── */
    List<int>* nums = new List<int>{ 1, 2, 3, 4 };
    defer delete nums;
    auto out = nums->Filter((int x) => x > 1).Map(dbl);
    check(out.Count() == 3, "List.Map after Filter: count");
    check(out.Get(0) == 4 && out.Get(1) == 6 && out.Get(2) == 8,
          "List.Map applies fn to each element");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
