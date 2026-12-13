/* EXPECT compile-fail
 * "literal" + int is an error when the result becomes a String.
 */
#include <stdio.h>

int main() {
    String s = "rows: " + 128;
    printf("%s\n", s);
    return 0;
}
