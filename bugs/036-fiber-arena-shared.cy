/* bugs/036-fiber-arena-shared.cy
 * CY-FLAGS: -ffibers
 *
 * Fibers on one worker shared that worker's String arena.  A scope takes a
 * mark on entry and releases everything above it on exit, so when fiber A
 * parked inside a scope and fiber B made Strings, A's scope exit freed B's.
 * Four fibers each keeping one String across an `await`: 600 of 800 checks
 * read freed memory, with no channels involved.  (The root of most of
 * bugs/035.)
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-12 (include/cyfiber.h + include/cyfiber-arena.h: each
 * fiber has its own String and object registries, swapped into the
 * thread-locals while it runs; a finished fiber's are swept).
 */
#include <stdio.h>
#include <stdatomic.h>
#include "cyfiber.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

static atomic_long bad, done;

void worker(int id) {
    for (int i = 0; i < 200; i++) {
        String mine = f"fiber{id}-iter{i}-payload";
        await;
        if (mine != f"fiber{id}-iter{i}-payload") atomic_fetch_add(&bad, 1);
    }
    atomic_fetch_add(&done, 1);
}

int main(void) {
    for (int i = 0; i < 4; i++) go worker(i);
    add_scheduler(1);
    check(atomic_load(&done) == 4, "every fiber finishes");
    check(atomic_load(&bad) == 0, "no fiber sees another's Strings freed");
    cy_sched_shutdown();

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
