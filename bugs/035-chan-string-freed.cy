/* bugs/035-chan-string-freed.cy        (needs -ffibers; run-bugs.sh doesn't
 *                                       pass it: run by hand)
 *
 *   ./bin/classyc -I include -ffibers bugs/035-chan-string-freed.cy -eg
 *
 * A String sent on a Chan<String> is freed before the receiver reads it.
 * Chan<T>.Send copies the String pointer without taking a reference, and
 * the sender's loop scope releases the String after Send returns.  About
 * half of 200 received words are garbage, with 1 or 2 scheduler threads.
 * chan.h's header comment says to detach a String before sending, and that
 * works (the receiver then never releases it), but newdocs says nothing.
 *
 * Collections solve this with __adopt (the slot takes a reference) and
 * __share (a read takes a tracked reference).  For a channel, Send can
 * adopt, but Recv(T *out) writes through an out-parameter, and a String
 * tracked inside Recv is released when Recv returns: handing the channel's
 * reference to the caller's variable needs a decision on how out-parameter
 * Strings are owned (or a `T Recv()` / `bool TryRecv(out T)` shape).
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.  OPEN.
 */
#include <stdio.h>
#include <stdatomic.h>
#include "chan.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

static Chan<String> *words;
static Chan<int> *done;
static atomic_long received, garbled;

void speaker(int id) {
    for (int i = 0; i < 50; i++) words.Send(f"w{id}-{i}");
    done.Send(1);
}

void listener(void) {
    String w;
    while (words.Recv(&w)) {
        atomic_fetch_add(&received, 1);
        if (w.Length() < 4 || !w.StartsWith("w")) atomic_fetch_add(&garbled, 1);
    }
}

void closer(void) {
    int one;
    for (int i = 0; i < 4; i++) done.Recv(&one);
    words.Close();
}

int main(void) {
    words = new Chan<String>(4);
    done = new Chan<int>(4);
    for (int i = 0; i < 4; i++) go speaker(i);
    go listener();
    go closer();
    add_scheduler(1);
    long got = atomic_load(&received), bad = atomic_load(&garbled);
    check(got == 200, "every word arrives");
    check(bad == 0, "no word is garbled");
    printf("  (%ld received, %ld garbled)\n", got, bad);
    delete words;
    delete done;
    cy_sched_shutdown();

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
