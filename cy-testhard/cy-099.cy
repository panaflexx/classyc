/* Test 099: String methods chaining with edge cases */
#include <stdio.h>

int main() {
    String s = "  Hello World  ";

    // Chain multiple methods
    String r = s.Trim().Upper().Replace("WORLD", "CLASSYC").Lower();
    printf("chained: '%s'\n", r);

    // Empty string edge cases
    String empty = "";
    printf("empty length: %zu\n", empty.Length());
    printf("empty empty: %d\n", empty.Empty());
    printf("empty index: %d\n", empty.IndexOf("x"));
    printf("empty substr: '%s'\n", empty.Substr(0, 5));

    // Single char
    String one = "a";
    printf("one char upper: '%s'\n", one.Upper());
    printf("one char lower: '%s'\n", one.Lower());

    return 0;
}
