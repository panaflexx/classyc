/* bugs/004-list-oob-get.cy
 *
 * List<T> Get(i) with i beyond length – classic OOB.
 * Uses the idiomatic ClassyC brace-init + defer.
 *
 * Get is range-checked (OutOfBoundsException).  What was still wrong: Get is
 * open-coded at the call site, and its guard reported list.h's line with
 * the caller's file ("at 004-list-oob-get.cy:220").  Fixed 2026-12-11
 * (src/gen.c: an open-coded accessor's guards name the accessor's file).
 */

#include <stdio.h>
#include <string.h>
#include "list.h"

int main() {
    List<int>* xs = new List<int>{42};
    defer delete xs;

    int caught = 0, file_ok = 0;
    try {
        int v = xs->Get(5);   // OOB – length is 1
        printf("no throw: %d\n", v);
    } catch (OutOfBoundsException e) {
        caught = 1;
        const char *f = e.File != 0 ? e.File : "";
        size_t n = strlen(f);
        file_ok = n >= 6 && strcmp(f + n - 6, "list.h") == 0;
        printf("caught %s at %s:%d\n", e.ToString(), f, e.Line);
    }
    printf("throws: %d, site names list.h: %d\n", caught, file_ok);
    return caught && file_ok ? 0 : 1;
}
