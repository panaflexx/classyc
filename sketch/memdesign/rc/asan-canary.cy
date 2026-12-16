/* asan-canary.cy — must FAIL under aot-valgrind.sh: proves the checker sees
 * a free of a freed block and a read after free.  MEM-ALIVE: canary */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc, char **argv) {
    char *p = malloc(32);
    strcpy(p, "hello");
    unowned char *q = p;
    free(p);
    printf("%d\n", (int) strlen(q));   /* read after free through libc */
    return 0;
}
