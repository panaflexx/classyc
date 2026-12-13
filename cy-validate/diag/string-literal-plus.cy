/* string-literal-plus.cy — `"literal" + number` is C pointer arithmetic; where
 * the result becomes a String (the writer meant concatenation) it is an error.
 * Pointer uses and real concatenations stay legal. */
#include <stdio.h>

void take (String s) { printf ("%s\n", s); }
String ret (int n) { return "n=" + n; }                       /* WARN */

int main () {
    int n = 128;
    char *p = "abc";
    String t = "x";
    String a = "rows: " + 128;                                /* WARN */
    a = 2 + "rows: ";                                         /* WARN */
    take ("k" + n);                                           /* WARN */
    String b = (String) "rows: " + n;
    String c = t + n;
    String d = f"rows: {n}";
    String e = "a" + "b";
    char *q = p + 1;
    const char *r = "abc" + 1;                               /* WARN */
    printf ("%s %s %s %s %s %s %s\n", a, b, c, d, e, q, r);
    return 0;
}
