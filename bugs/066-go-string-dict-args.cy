/* CY-FLAGS: -ffibers
 *
 * 066: `go f (s, d)` with String / dict arguments.  The fiber runs later,
 * after the spawning loop's iteration has released its f-string and dict
 * literal; the args were passed as raw pointers with no reference, so the
 * fiber read freed memory.  The spawner now takes a reference for each and
 * the fiber drops it when the function returns. */
#include <stdio.h>
#include <string.h>
#include <cyfiber.h>

static int ok = 0, bad = 0;

static void worker (String s, dict d, int i) {
    char want[32];
    await;
    snprintf (want, sizeof want, "req-%d", i);
    if (strcmp ((const char *) s, want) == 0 && (int) d.i == i) ok++;
    else bad++;
}

int main () {
    for (int i = 0; i < 50; i++) {
        dict d = { "i": i };
        go worker (f"req-{i}", d, i);
    }
    String junk = f"JUNKJUNK{1}";             /* reuses freed blocks, if any */
    for (int k = 0; k < 100; k++) await;
    if (ok != 50) { printf ("FAIL %d of 50 fibers saw their arguments\n", ok); return 1; }
    printf ("ok %s\n", (const char *) junk);
    return 0;
}
