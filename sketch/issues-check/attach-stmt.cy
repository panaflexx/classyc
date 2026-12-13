/* EXPECT run
 * The attach statement, as opposed to String.Attach.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main() {
    char *p = (char *)malloc(3);
    if (!p) return 2;
    memcpy(p, "ok", 3);
    attach p;
    printf("stmt=%s ptr=%p\n", p, (void *)p);
    free(p);
    return 0;
}
