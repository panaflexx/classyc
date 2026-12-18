/* 060: a String / dict stored into a local C struct field inside a loop must outlive the iteration.
 *
 * The per-iteration release only stayed off when the loop body assigned a
 * plain variable (`s = ...`), not a field or element of one (`v.s = ...`),
 * so the value was freed at the end of the iteration that made it. */
#include <stdio.h>
#include <string.h>

struct S { String s; dict d; };

int main () {
    int fails = 0;
    struct S v;
    for (int i = 0; i < 3; i++) {
        v.s = f"item{i}";
        v.d = { "i": i };
    }
    String junk = f"ZZZZZ{9}";           /* reuses a freed block, if any */
    dict junk2 = { "zz": 99 };
    if (strcmp ((const char *) v.s, "item2") != 0) {
        printf ("FAIL v.s = \"%s\"\n", (const char *) v.s); fails++;
    }
    if ((int) v.d.i != 2) { printf ("FAIL v.d.i = %d\n", (int) v.d.i); fails++; }
    if (fails == 0) printf ("ok %s %d\n", (const char *) junk, (int) junk2.zz);
    return fails;
}
