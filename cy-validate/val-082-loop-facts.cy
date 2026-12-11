/* REQUIRES: -fsafety-errors */
/* val-082-loop-facts.cy — what midopt knows inside and after a loop.
 *
 *   midopt ran a loop body with the facts from before the loop, as if
 *   every iteration were the first, and kept them after the loop:
 *     - `prev = NULL; for (...) { if (i) prev->next = x; prev = x; }` was a
 *       "definite null dereference";
 *     - `i = 0` stayed [0,0], so `a[i - 1]` was "definitely" out of bounds;
 *     - `p = &n; for (...) { p->v; p = NULL; }` lost its null check and
 *       segfaulted on the second iteration instead of throwing.
 *   `&((T *) 0)->f` (offsetof) was a "definite null dereference" too.
 *   -fsafety-errors makes any of those false diagnostics a compile error.
 *
 * Run: ./bin/classyc -I include -fsafety-errors cy-validate/val-082-loop-facts.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>
#include <stddef.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

typedef struct Node { struct Node *next; int v; } Node;
typedef struct { int a; long b; char c[4]; } Rec;

int link_list(Node *a, int n) {
    Node *prev = NULL;
    for (int i = 0; i < n; i++) {
        a[i].v = i; a[i].next = NULL;
        if (i > 0) prev->next = &a[i];
        prev = &a[i];
    }
    int s = 0;
    for (Node *p = &a[0]; p; p = p->next) s += p->v;
    return s;
}

int prev_index(int nOld, int nNew) {
    int pg[5] = {10, 20, 30, 40, 50}, s = 0, i;
    for (i = 0; i < nNew; i++) {
        if (i < nOld) s += pg[i];
        else s += pg[i - 1];
    }
    return s;
}

int found_after_loop(Node *a, int n, int want) {
    int i;
    Node *p = NULL;
    for (i = 0; i < n; i++) {
        p = &a[i];
        if (p->v == want) break;
    }
    if (i >= n) return -1;
    return p->v;
}

int count_chars(const char *s) {
    if (!s) return 0;
    const char *p = s;
    while (*p) p++;
    return (int)(p - s);
}

int main() {
    Node a[4];
    check(link_list(a, 4) == 6, "a list linked through prev->next");
    check(prev_index(1, 3) == 40, "a[i - 1] for i past the first iteration");
    check(found_after_loop(a, 4, 2) == 2, "a pointer set in a loop is usable after it");
    check(count_chars("hello") == 5, "a pointer walked with p++");
    check(offsetof(Rec, c) == 16, "offsetof is address arithmetic, not a dereference");

    int caught = 0, s = 0;
    Node n = {NULL, 5};
    Node *p = &n;
    try {
        for (int k = 0; k < 3; k++) { s += p->v; p = NULL; }
    } catch (Exception e) { caught = 1; }
    check(caught, "a pointer nulled in the loop is checked on the next iteration");

    int arr[4] = {1, 2, 3, 4};
    int i = 0;
    caught = 0;
    try {
        while (s < 100) { s += arr[i]; i += 3; }
    } catch (Exception e) { caught = 1; }
    check(caught, "an index stepped past the end in a loop is checked");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
