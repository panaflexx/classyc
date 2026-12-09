/* bench-oop-events.cy — Event<void(A...)> (OOP 4c).
 *
 *   A-C. Fire with 1 / 4 / 16 handlers       per handler call
 *   D.   hand-rolled List<Func> of 16         the same work without Event
 *   E.   += then -= (same handler)            add/remove churn on a live Event
 *   F.   Fire where a handler unsubscribes    the copy-while-firing path
 *        and resubscribes itself              (__event_unshare per Fire)
 *   G.   closure handlers (captured state)    env copied inline into the block
 *
 *   classyc -I include -O2 cy-bench/bench-oop-events.cy -eg
 */
#include <stdio.h>
#include <time.h>
#include "list.h"

#ifndef BENCH_N
#define BENCH_N 4000000
#endif

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1.0e6;
}

int failures = 0;
void expect(long got, long want, const char *what) {
    if (got != want) { printf("  !! CHECK FAILED: %s (%ld != %ld)\n", what, got, want); failures++; }
}
void row(const char *name, double ms, long n, const char *unit) {
    printf("  %-40s %8.1f ms  %6.2f ns/%s\n", name, ms, ms * 1.0e6 / n, unit);
}

long total = 0;
void on_tick(int v) { total += v; }

class Bus {
    Event<void(int)> Tick;
    int Toggles;
    void Flip(int v) {                 /* unsubscribes and resubscribes while firing */
        total += v;
        Toggles++;
        Tick -= Flip;
        Tick += Flip;
    }
};

typedef Func<void(int)> Handler;

long fire_n(int handlers, long n) {
    Bus *b = new Bus();
    for (int j = 0; j < handlers; j++) b.Tick += on_tick;
    total = 0;
    for (long i = 0; i < n; i++) b.Tick(1);
    delete b;
    return total;
}

int main() {
    long n = BENCH_N;
    double t0;
    printf("=== Event bench  (N=%ld) ===\n", n);

    t0 = now_ms(); expect(fire_n(1, n * 8), n * 8, "A");
    row("A. Fire, 1 handler", now_ms() - t0, n * 8, "call");
    t0 = now_ms(); expect(fire_n(4, n * 2), n * 8, "B");
    row("B. Fire, 4 handlers", now_ms() - t0, n * 8, "call");
    t0 = now_ms(); expect(fire_n(16, n / 2), n * 8, "C");
    row("C. Fire, 16 handlers", now_ms() - t0, n * 8, "call");

    auto hs = new List<Handler>();
    for (int j = 0; j < 16; j++) hs.Add(on_tick);
    total = 0; t0 = now_ms();
    for (long i = 0; i < n / 2; i++) for (Handler h in hs) h(1);
    row("D. List<Func>, 16 handlers (no Event)", now_ms() - t0, n * 8, "call");
    expect(total, n * 8, "D");
    delete hs;

    Bus *b = new Bus();
    b.Tick += on_tick;                 /* one resident handler */
    t0 = now_ms();
    for (long i = 0; i < n; i++) { b.Tick += on_tick; b.Tick -= on_tick; }
    row("E. += / -= pair", now_ms() - t0, n, "pair");
    expect(b.Tick.Count(), 1, "E");
    delete b;

    b = new Bus();
    b.Tick += b.Flip;
    total = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) b.Tick(1);
    row("F. Fire, handler re-subscribes itself", now_ms() - t0, n, "fire");
    expect(total + b.Toggles + b.Tick.Count(), 2 * n + 1, "F");
    delete b;

    b = new Bus();
    long hits[4] = {0, 0, 0, 0};
    long *hp = hits;
    for (int j = 0; j < 4; j++) b.Tick += v => hp[j] += v * (j + 1);
    t0 = now_ms();
    for (long i = 0; i < n * 2; i++) b.Tick(1);
    row("G. Fire, 4 closure handlers", now_ms() - t0, n * 8, "call");
    expect(hits[0] + hits[1] + hits[2] + hits[3], n * 2 * 10, "G");
    delete b;

    if (failures > 0) { printf("FAILURES: %d\n", failures); return 1; }
    printf("OK\n");
    return 0;
}
