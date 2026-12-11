/* val-080-c-free-patterns.cy — plain C freeing that the ownership analysis
 * used to reject as "double-free risk".
 *
 *   memset (p, 0, sizeof *p); free (p);   memset was not known to keep no
 *                                         reference to p (libvorbis).
 *   clear (p); free (p);                  clear's only use of p sits under
 *                                         `if (p)`, and clear was prototyped
 *                                         before its definition, so the call
 *                                         found no summary (libogg).
 *
 * Run: ./bin/classyc -I include cy-validate/val-080-c-free-patterns.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

typedef struct { char *body; long *vals; int n; } Stream;

int stream_clear(Stream *os);   /* prototyped first, as in libogg */

int stream_destroy(Stream *os) {
    if (os) {
        stream_clear(os);
        free(os);
    }
    return 0;
}

int stream_clear(Stream *os) {
    if (os) {
        if (os->body) free(os->body);
        if (os->vals) free(os->vals);
        memset(os, 0, sizeof(*os));
    }
    return 0;
}

void wipe_and_free(Stream *p) {
    if (p) {
        memset(p, 0, sizeof(*p));
        free(p);
    }
}

int main() {
    Stream *s = calloc(1, sizeof(Stream));
    s->body = malloc(16);
    strcpy(s->body, "abc");
    check(strlen(s->body) == 3, "the stream is usable before destroy");
    stream_destroy(s);

    Stream *t = calloc(1, sizeof(Stream));
    t->n = 5;
    check(t->n == 5, "the struct is usable before wipe");
    wipe_and_free(t);

    check(1, "both free patterns compile");
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
