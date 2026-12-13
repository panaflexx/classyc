/* bugs/039-list-pop-leaks-string-func.cy
 *
 * List<String>.Pop() and List<Func<...>>.Pop() leak every popped element
 * (~48 B/pop for String, ~32 B/pop for a capturing Func env).  List.Add()
 * takes an untracked reference / cloned environment (__adopt), and Pop()
 * zeroes the slot and returns `move item` without handing that reference
 * over to the caller's String arena (as c2m_str_coll_take does for Chan),
 * so neither ~List nor the caller's scope ever drops it.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (include/list.h + src/check.c + src/gen.c: List.Pop()
 * calls __take(item) to hand a popped String ref or Func env over to the
 * caller's String arena via c2m_str_coll_take).
 */
#include <stdio.h>
#include <malloc.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}
long heap_bytes(void) { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

typedef Func<int(int)> IntFn;

int main(void) {
    /* 1. List<String>.Pop() */
    for (int round = 0; round < 2; round++) {
        long h0 = heap_bytes();
        for (int i = 0; i < 5000; i++) {
            List<String> xs;
            xs.Add(f"pop-str-{i:04d}-0123456789abcdef");
            String s = xs.Pop();
            if (s.Length() == 0) failed++;
        }
        if (round == 1) {
            long grew = heap_bytes() - h0;
            check(grew < 16384, "List<String>.Pop() does not leak over 5000 rounds");
            if (grew >= 16384) printf("    (grew %ld bytes)\n", grew);
        }
    }

    /* 2. List<Func>.Pop() */
    for (int round = 0; round < 2; round++) {
        long h0 = heap_bytes();
        for (int i = 0; i < 5000; i++) {
            List<IntFn> xs;
            int k = i;
            xs.Add(x => x + k);
            IntFn f = xs.Pop();
            if (f(1) != i + 1) failed++;
        }
        if (round == 1) {
            long grew = heap_bytes() - h0;
            check(grew < 16384, "List<Func>.Pop() does not leak over 5000 rounds");
            if (grew >= 16384) printf("    (grew %ld bytes)\n", grew);
        }
    }

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
