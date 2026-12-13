/* EXPECT run
 * String.Attach adopts a malloc'd buffer and the result prints.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main() {
    char *p = (char *)malloc(3);
    if (!p) return 2;
    memcpy(p, "ok", 3);
    String s = String.Attach(p);
    printf("attached=%s\n", s);
    return s == "ok" ? 0 : 1;
}
