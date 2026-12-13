/* bugs/037-chan-class-value-strings.cy
 * CY-FLAGS: -ffibers
 *
 * A class value that owns a String, sent on a Chan<Msg>, arrives with its
 * String freed: all 300 messages are garbage.  Chan<T> moves T's bytes; the
 * sender's Msg (and its String field) is destroyed when the sender's scope
 * ends.  Chan<String> is fixed (bugs/035: __str_hold / __str_take), but a
 * class value needs value ownership instead: Send keeps an owned deep copy
 * (as List.Add's __adopt), and Recv must destroy what *out held before it
 * overwrites it (or every received value but the last leaks), which
 * depends on how by-value class parameters and out-parameters are owned.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-12.
 * Fixed 2026-12-13:
 *   - Chan<T> now stages values in an aligned raw byte buffer and transfers
 *     ownership with two intrinsics, __chan_hold(dst, v) and
 *     __chan_take(out, src), plus __destroy(*(T *)buf) on failed sends and
 *     in ~Chan().
 *   - Evaluating v directly in __chan_hold avoids taking &v on a borrowed
 *     by-value parameter (which previously triggered note_value_param_write,
 *     causing Send to adopt and immediately destroy v on return).
 *   - __chan_hold deep-copies copyable class values (and refs Strings /
 *     clones Func envs) while transferring move-only class values as-is;
 *     __chan_take destroys *out's old class value before overwriting it
 *     (and leaves *out untouched when Recv/TryRecv/RecvTimeout fails).
 */
#include <stdio.h>
#include <stdatomic.h>
#include "chan.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class Msg { int N; String Text; };

static Chan<Msg> *ch;
static atomic_long got, garbled;

void sender(void) {
    for (int i = 0; i < 300; i++) {
        Msg m;
        m.N = i;
        m.Text = f"msg-{i}-body";
        ch.Send(m);
    }
    ch.Close();
}

void receiver(void) {
    Msg m;
    while (ch.Recv(&m)) {
        await;
        if (m.Text != f"msg-{m.N}-body") atomic_fetch_add(&garbled, 1);
        atomic_fetch_add(&got, 1);
    }
}

int main(void) {
    ch = new Chan<Msg>(4);
    go sender();
    go receiver();
    add_scheduler(1);
    check(atomic_load(&got) == 300, "every message arrives");
    check(atomic_load(&garbled) == 0, "no message's String is freed");
    delete ch;

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
