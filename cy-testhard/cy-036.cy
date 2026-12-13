/* Test 036: String with various operations */
#include <stdio.h>

int main() {
    String s = "Hello World";
    printf("length: %zu\n", s.Length());
    printf("substring: %s\n", s.Substr(0, 5));
    printf("index: %d\n", s.IndexOf("World"));
    return 0;
}