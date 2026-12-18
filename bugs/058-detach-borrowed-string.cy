/* 058: detaching a borrowed String must not steal the caller's reference.
 *
 * c2m_str_detach scanned the whole String registry, so `s.Detach ()` on a
 * parameter took over the *caller's* scope entry: once the callee dropped
 * its detached copy, the caller's variable dangled.  Compiled code now uses
 * c2m_str_detach_at (mark, s), which only takes over the calling function's
 * own entries and otherwise adds a reference. */
#include <stdio.h>
#include <string.h>

void c2m_str_drop (const char *s);

/* The String's {magic, rc} header: free () overwrites it, so this tells a
   live String from a freed one without depending on block reuse. */
static int live_rc (String s) {
    unsigned *h;
    memcpy (&h, &s, sizeof h);
    return h[-2] == 0x5c2a7e11u ? (int) h[-1] : -1;
}

static void detach_and_drop (String s) {
    String d = s.Detach ();
    c2m_str_drop (d);
}

int main () {
    int fails = 0;
    String a = f"caller-{1}";
    detach_and_drop (a);
    String junk = f"YYYYYYY{2}";  /* same size: reuses a's block if it was freed */
    if (live_rc (a) != 1) {
        printf ("FAIL caller's String was released by the callee (rc %d)\n", live_rc (a));
        fails++;
    } else if (strcmp ((const char *) a, "caller-1") != 0) {
        printf ("FAIL caller's String changed: \"%s\"\n", (const char *) a);
        fails++;
    }
    if (fails == 0) printf ("ok %s\n", (const char *) junk);
    return fails;
}
