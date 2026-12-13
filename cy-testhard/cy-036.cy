/* Test 036: String with various operations */
#include <stdio.h>

int main() {
    String s = "Hello World";
    printf("length: %zu\n", s.Length());
    printf("substring: %s\n", s.Substr(0, 5));
    printf("find: %d\n", s.Find("World"));
    return 0;
}