/* Test 030: String with methods */
#include <stdio.h>

int main() {
    String s = "  Hello World  ";
    printf("trimmed: '%s'\n", s.Trim());
    printf("upper: '%s'\n", s.Upper());
    printf("length: %zu\n", s.Length());
    return 0;
}