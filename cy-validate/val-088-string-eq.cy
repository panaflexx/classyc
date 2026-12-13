/* val-088-string-eq.cy — String == / != compare text, not addresses.
 *
 *   String == String and String == "literal" use c2m_str_equals
 *   (a null String counts as "").
 *   s == 0, s == NULL, and s == (String)0 stay null tests.
 *   char * comparisons, and String == a char * variable, stay addresses.
 *   < <= > >= on Strings are unchanged (still addresses).
 *
 * Run:  ./bin/classyc -g -I include cy-validate/val-088-string-eq.cy -eg
 */
#include <stdio.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

int main() {
    printf("=== val-088 String == text ===\n\n");

    String x = "abc";
    String y = (String) "ab" + "c";          /* different address, same text */
    String z = (String) "ab" + "d";

    check(x == y,                         "heap copy == literal String");
    check(!(x != y),                      "!= is the opposite of ==");
    check(x != z && !(x == z),            "different text");
    check(x == "abc" && "abc" == y,       "String == literal, both sides");
    check(y != "ab" && !(y == "abcd"),    "prefix and longer text differ");
    check((x == y) == x.Equals(y),        "== agrees with equals(), same text");
    check((x == z) == x.Equals(z),        "== agrees with equals(), different text");

    int took = 0;
    if (y == "abc" && y != "nope") took = 1;
    check(took,                           "if (s == literal && s != other)");
    int as_value = (y == x);
    check(as_value == 1,                  "== is a 0/1 value");

    String empty = "";
    String blank = (String) "" + "";
    check(empty == blank && empty == "",  "empty Strings");

    String n = 0;
    check(n == 0 && n == NULL,            "s == 0 and s == NULL are null tests");
    check(n == (String) 0,                "(String)0 is a null test");
    check(!(empty == 0),                  "\"\" is not a null String");
    check(n == empty && n == "",          "null String counts as \"\", like equals()");
    check(n.Equals("") == 1,              "equals() still treats null as \"\"");
    check(!(n == z),                      "null String != \"abd\"");

    /* Pointer identity stays for char * and for String == char * variable. */
    char *lit = "abc";
    char *other = (char *) y;
    check(lit != other,                   "char * == char * is still addresses");
    check(!(x == other) && x != other,    "String == char * variable is addresses");
    check(y == other,                     "String == its own char * is the same address");

    String ee = (String) "é" + "é";
    check(ee == "éé",                     "UTF-8 bytes");

    List<String> *xs = new List<String>();
    defer delete xs;
    xs.Add(y);
    check(xs.Contains("abc"),             "List.Contains still matches text");
    check(xs.Contains(x),                 "List.Contains(String) matches text");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
