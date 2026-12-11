/* midopt-loops.c — midopt's definite null / out-of-bounds diagnostics
 * around loops.  Lines marked WARN must warn; no other line may.
 * cy-validate/run-diag.sh */
#include <stdio.h>
#include <stddef.h>

typedef struct Node { struct Node *next; int v; } Node;
typedef struct { int a; long b; char c[4]; } Rec;
int g, arr[4];

/* Not bugs: the loop writes these, or they are not dereferences. */
int fine(Node *a, int n, const char *s) {
    Node *prev = NULL;
    for (int i = 0; i < n; i++) {
        if (i > 0) prev->next = &a[i];
        prev = &a[i];
    }
    int pg[5] = {1, 2, 3, 4, 5}, i;
    for (i = 0; i < n; i++) g += i < 1 ? pg[i] : pg[i - 1];
    Node *p = NULL;
    for (i = 0; i < n; i++) { p = &a[i]; if (p->v == 3) break; }
    if (i < n) g += p->v;
    g += (int) offsetof(Rec, c);
    if (s) { const char *q = s; while (*q) q++; g += (int) (q - s); }
    return g;
}

/* Bugs: the loop does not write these. */
int bugs(int n) {
    Node *p = NULL;
    for (int i = 0; i < n; i++) g += p->v;          /* WARN */
    int k = 0;
    while (g < 3) g++;
    arr[k - 1] = 1;                                 /* WARN */
    Node *q = NULL;
    do { g++; } while (g < 10);
    return q->v;                                    /* WARN */
}

int main(void) { return 0; }
