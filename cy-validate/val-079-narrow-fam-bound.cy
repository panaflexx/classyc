/* val-079-narrow-fam-bound.cy — a trailing array bounded by a short count.
 *
 *   SQLite's structs keep a 16-bit or 8-bit capacity next to a trailing
 *   `a[1]` array.  The bounds check loads that field into a temp, and a
 *   16-bit temp came out as a long double register: the module failed to
 *   load with "wrong type for var D_5: got 'i16'".
 *
 * Run: ./bin/classyc -I include cy-validate/val-079-narrow-fam-bound.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>
#include <stdlib.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

typedef struct { short nAlloc; int a[1]; } S16;
typedef struct { unsigned char nAlloc; int a[1]; } U8;

int main() {
    S16 *s = malloc(sizeof(S16) + 7 * sizeof(int));
    s->nAlloc = 8;
    for (int i = 0; i < 8; i++) s->a[i] = i * i;
    check(s->a[7] == 49, "a short capacity bounds the trailing array");

    U8 *u = malloc(sizeof(U8) + 3 * sizeof(int));
    u->nAlloc = 4;
    for (int i = 0; i < 4; i++) u->a[i] = i + 1;
    check(u->a[3] == 4, "an unsigned char capacity bounds the trailing array");

    int caught = 0;
    try { s->a[8] = 0; } catch (Exception e) { caught = 1; }
    check(caught, "an index past the short capacity throws");

    free(s); free(u);
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
