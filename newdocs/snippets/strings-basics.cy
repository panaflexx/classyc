/* Strings: literals, concatenation, f-strings and the built-in methods. */
#include <stdio.h>
#include <string.h>
#include "list.h"

int main() {
    String s = "  Schöne Grüße  ";
    String t = s.trim().upper();
    printf("[%s] length %zu code points, %zu bytes\n", t, t.length(), strlen(t));

    /* + concatenates when one side is a String; numbers are converted */
    String name = "rows";
    String line = name + ": " + 128 + ", ratio " + 0.5;
    printf("%s\n", line);

    /* f-strings: any expression in braces; {{ and }} are literal braces */
    int a = 3, b = 4;
    printf("%s\n", f"{a} + {b} = {a + b} {{not interpolated}}");

    /* search */
    String h = "hello world";
    printf("find: %zu, missing: %d, contains: %d\n",
           h.find("world"), h.find("xyz") == (size_t) -1, h.contains("lo w"));
    printf("starts/ends: %d %d\n", h.starts_with("hell"), h.ends_with("world"));

    /* replace: all occurrences, or positional (pos, len, text) */
    printf("%s | %s\n", "a.b.c".replace(".", "/"), h.replace(0, 5, "HELLO"));
    printf("substr: %s, lower: %s\n", h.substr(6, 5), "MiXeD".lower());

    /* split / join */
    List<String> *parts = "a,b,c".split(",");
    defer delete parts;
    printf("%d parts, joined: %s\n", parts.Count(), parts.join(" | "));

    /* == / != compare text, the same rule as equals() */
    String x = "abc";
    String y = (String) "ab" + "c";
    printf("equals %d, == %d, != %d, strcmp %d\n", x.equals(y), x == y, x != y, strcmp(x, y));

    int sw = 0;
    switch (y) {
    case "no": sw = 1; break;
    case "abc": sw = 2; break;
    default: sw = 3; break;
    }
    printf("switch %d\n", sw);
    return 0;
}
