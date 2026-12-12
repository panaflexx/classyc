/* fstring-spec.cy — an f-string format spec is a basic printf spec with a
 * conversion letter; anything else, or an argument of the wrong kind, is
 * one clear error (it used to print a stray fragment and cascade). */
#include <stdio.h>

int main () {
    int n = 7;
    double x = 1.5;
    String s = "s";
    String a = f"[{n:5}]";                                    /* WARN */
    String b = f"[{x:.2}]";                                   /* WARN */
    String c = f"[{n:04q}]";                                  /* WARN */
    String d = f"[{n:s}]";                                    /* WARN */
    String e = f"[{s:d}]";                                    /* WARN */
    String ok = f"[{n:04d}] [{x:.2f}] [{s:3s}] [{x:d}]";
    printf ("%s %s %s %s %s %s\n", a, b, c, d, e, ok);
    return 0;
}
