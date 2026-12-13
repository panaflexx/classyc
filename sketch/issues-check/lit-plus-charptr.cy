/* EXPECT run
 * "literal" + int stays pointer arithmetic when the result is char *.
 */
#include <stdio.h>

int main() {
    char *p = "hello" + 1;
    const char *base = "ab";
    const char *q = base + 10;
    printf("in=%s\n", p);
    printf("rows=%s\n", "rows: " + 3);
    printf("past=%ld\n", (long)(q - base));
    return 0;
}
