/* Strings: literals, concatenation, f-strings and the built-in methods. */
#include <stdio.h>
#include <string.h>
#include "list.h"

int main() {
    String s = "  Schöne Grüße  ";
    String t = s.Trim().Upper();
    printf("[%s] length %zu code points, %zu bytes\n", t, t.Length(), strlen(t));

    /* + concatenates when one side is a String; numbers are converted */
    String name = "rows";
    String line = name + ": " + 128 + ", ratio " + 0.5;
    printf("%s\n", line);

    /* f-strings: any expression in braces; {{ and }} are literal braces */
    int a = 3, b = 4;
    printf("%s\n", f"{a} + {b} = {a + b} {{not interpolated}}");

    /* search */
    String h = "hello world";
    printf("index: %d, missing: %d, contains: %d, last: %d\n",
           h.IndexOf("world"), h.IndexOf("xyz"), h.Contains("lo w"), h.LastIndexOf("o"));
    printf("starts/ends: %d %d\n", h.StartsWith("hell"), h.EndsWith("world"));

    /* replace: all occurrences, or positional (pos, len, text) */
    printf("%s | %s\n", "a.b.c".Replace(".", "/"), h.Replace(0, 5, "HELLO"));
    printf("substr: %s, lower: %s\n", h.Substr(6, 5), "MiXeD".Lower());

    /* split / join */
    List<String> *parts = "a,b,c".Split(",");
    defer delete parts;
    printf("%d parts, joined: %s\n", parts.Count(), parts.Join(" | "));

    /* == / != compare text, the same rule as Equals() */
    String x = "abc";
    String y = (String) "ab" + "c";
    printf("equals %d, == %d, != %d, strcmp %d\n", x.Equals(y), x == y, x != y, strcmp(x, y));

    int sw = 0;
    switch (y) {
    case "no": sw = 1; break;
    case "abc": sw = 2; break;
    default: sw = 3; break;
    }
    printf("switch %d\n", sw);
    return 0;
}
