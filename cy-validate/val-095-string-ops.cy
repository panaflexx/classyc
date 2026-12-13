/* val-095-string-ops.cy — validation for String text operators:
 *   < <= > >= order the text by bytes (UTF-8 code point order), a null
 *   String is ""; `s += x` is `s = s + x` on variables, fields, properties
 *   and elements; nameof / typeof give a String (== compares text).
 */

#include <stdio.h>
#include <string.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

enum Color { red, green, blue };
class Ship { int X; };
class C { String S; String P { get; set; } };
String g;
Color pick(int i) { return i == 0 ? red : i == 1 ? green : blue; }

int main() {
    /* ordering */
    String a = "abd", b = "abc", c = (String) "ab" + "c", e = "", n = null;
    check(b < a && !(a < b) && a > b && !(b > a), "< > by text");
    check(b <= c && b >= c && !(b < c) && !(b > c), "equal text: <= >= true, < > false");
    check(e < b && !(b < e), "empty sorts first");
    check(!(n < e) && n <= e && n >= e, "null is the empty string");
    check(b < "abd" && "abb" < b, "String vs literal, both sides");
    String x = "é", y = "z", z = "😀";
    check(y < x && x < z, "UTF-8 sorts by code point");
    check("Z" < (String) "a", "uppercase before lowercase");
    check((a < b ? 1 : 2) == 2, "in a ternary");
    auto l = List<String>(); l.Add("pear"); l.Add("apple"); l.Add("fig");
    l.Sort((String s1, String s2) => s1 < s2 ? -1 : s1 > s2 ? 1 : 0);
    check(l[0] == "apple" && l[1] == "fig" && l[2] == "pear", "sort with < in a comparator");

    /* += */
    C o; o.S = "a"; o.P = "p";
    o.S += "b"; o.P += "q"; g += "G"; g += 1;
    C *po = &o; po->S += "!";
    l[0] += "s";
    String s = "s"; for (int i = 0; i < 3; i++) s += i;
    String t = "t"; String r = (t += "u");
    check(o.S == "ab!" && o.P == "pq" && g == "G1", "+= on fields, a property, a global");
    check(l[0] == "apples" && s == "s012", "+= on an element, in a loop");
    check(t == "tu" && r == "tu", "+= is an expression");

    /* nameof / typeof */
    Color col = blue;
    Ship sh;
    check(col.nameof() == "blue" && pick(1).nameof() == "green", "enum nameof == literal");
    check(nameof<Color>() == "Color" && typeof<Ship *>() == "Ship*" && nameof(sh) == "sh",
          "nameof<T>, typeof<T>, nameof(id)");
    String nm = col.nameof();
    nm += "!";
    check(nm == "blue!" && green.nameof() < red.nameof(), "String methods and ordering");
    check(strlen(col.nameof()) == 4, "still usable as a char *");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
