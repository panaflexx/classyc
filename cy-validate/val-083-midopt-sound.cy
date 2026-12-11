/* val-083-midopt-sound.cy — midopt removes a null or bounds check only when
 * it holds on every path that reaches it.
 *
 * Each case below used to lose its check (segfault, or a silent write out
 * of bounds) because midopt walked the code in source order and carried
 * facts along paths that don't exist:
 *   - `case 2:` saw `case 1:`'s assignment;
 *   - a goto label saw only the fall-through path;
 *   - a catch handler saw the end of the try body, not the throw point;
 *   - `*pj = 100` left j's old value [0,0] in place;
 *   - a continue / break carried a state the loop head / exit never saw.
 * Each must throw.  The loop-head states now come from a fixpoint
 * (val-082 covers the facts it keeps).
 *
 * Run: ./bin/classyc -I include cy-validate/val-083-midopt-sound.cy -eg
 * @expect: exit 0
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

typedef struct N { int v; } N;
int arr[4];

int by_case(int x) {
    N n = {5};
    N *p = NULL;
    int s = 0;
    switch (x) {
    case 1: p = &n; break;
    case 2: s = p->v; break;
    }
    return s;
}

int by_goto(int x) {
    N n = {7};
    N *p = NULL;
    if (x) goto use;
    p = &n;
use:
    return p->v;
}

void maybe_throw(int x) { if (x) throw new RuntimeException("x"); }

int by_catch(int x) {
    N n = {5};
    N *p = NULL;
    int s = 0, caught = 0;
    try {
        maybe_throw(x);
        p = &n;
    } catch (Exception e) {
        try { s = p->v; } catch (Exception e2) { caught = 1; }
    }
    return caught;
}

int by_alias() {
    int j = 0;
    int *pj = &j;
    *pj = 100;
    arr[j] = 1;
    return 0;
}

int by_continue(int n) {
    N a = {1};
    N *p = &a;
    int s = 0;
    for (int i = 0; i < n; i++) {
        if (i == 1) { p = NULL; continue; }
        s += p->v;
    }
    return s;
}

int by_break(int n) {
    N a = {1};
    N *p = &a;
    for (int i = 0; i < n; i++) {
        p = NULL;
        if (i == 0) break;
        p = &a;
    }
    return p->v;
}

int by_switch_continue(int n) {
    N a = {1};
    N *p = &a;
    int s = 0;
    for (int i = 0; i < n; i++) {
        switch (i) {
        case 1: p = NULL; continue;
        default: break;
        }
        s += p->v;
    }
    return s;
}

int throws(int k) {
    int t = 0;
    try {
        switch (k) {
        case 0: by_case(2); break;
        case 1: by_goto(1); break;
        case 2: by_alias(); break;
        case 3: by_continue(3); break;
        case 4: by_break(3); break;
        case 5: by_switch_continue(3); break;
        }
    } catch (Exception e) { t = 1; }
    return t;
}

int main() {
    check(throws(0), "case 2 does not see case 1's assignment");
    check(throws(1), "a goto label sees the jumping path");
    check(by_catch(1), "a catch handler sees the state at the throw");
    check(throws(2), "a store through a pointer to a local updates its range");
    check(throws(3), "a continue's state reaches the next iteration");
    check(throws(4), "a break's state reaches the code after the loop");
    check(throws(5), "a continue inside a switch belongs to the loop");
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
