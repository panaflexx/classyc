/* da-uninit.c — definite-assignment ("use of uninitialized value").
 * Lines marked WARN must warn; no other line may.  cy-validate/run-diag.sh */
#include <stdio.h>
#include <stdlib.h>

typedef struct { int n; int p1, p2; char *aColl[1]; } K;
static K g;
static int get(int n, K **pp) { *pp = &g; return n; }

/* An assignment before a loop reaches a read inside it.  The loop's back
   edge used to meet as "uninitialized" (SQLite: 1,251 warnings). */
int loop_read(K *a) {
    K *p;
    int acc = 0;
    p = &a[0];
    for (int i = 0; i < p->p2; i++) acc += p->p1;
    return acc;
}

/* Assigned at the top of an outer loop, read in a nested loop in a switch
   (SQLite's VDBE). */
int nested(K *a, int n) {
    K *pOp;
    int acc = 0;
    for (int pc = 0; pc < n; pc++) {
        pOp = &a[pc];
        switch (pOp->n) {
        case 1:
            for (int i = 0; i < pOp->p2; i++) acc += pOp->p1;
            break;
        }
    }
    return acc;
}

/* An out-parameter is a write, not a read. */
int out_param(void) {
    K *p;
    int rc = get(1, &p);
    return rc + p->n;
}

/* sizeof does not evaluate its operand. */
int size_first(K *src, int n) {
    if (n == 1) {
        return 0;
    } else if (n == 2) {
        K *k;
        int nByte;
        nByte = sizeof(*k) + (src->n - 1) * sizeof(k->aColl[0]);
        k = malloc(nByte);
        k->n = src->n;
        n = k->n;
        free(k);
    }
    return n;
}

/* Real ones still warn. */
int real(int argc) {
    int *p, *q, *r, v = 0;
    if (argc > 5) q = &v;
    v += *q;                    /* WARN */
    for (int i = 0; i < argc; i++) { if (i == 3) r = &v; }
    v += *r;                    /* WARN */
    v += *p;                    /* WARN */
    return v;
}

/* A store through a never-assigned pointer (was bugs/007-null-deref-warning.cy). */
int store_uninit(void) {
    int *p;
    *p = 42;                    /* WARN */
    return 0;
}

int main(void) { return 0; }
