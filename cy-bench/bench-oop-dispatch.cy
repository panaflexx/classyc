/* bench-oop-dispatch.cy — cost of each way to call a method (OOP 1-3, 5a).
 *
 * Same tiny body (k * Rate + Bias) behind every kind of call:
 *   A. plain C function                       baseline
 *   B. non-virtual method                     direct, inlinable
 *   C. virtual method nobody overrides        devirtualized (5a) -> direct
 *   D. sealed override through the leaf type  devirtualized (5a) -> direct
 *   E. virtual, overridden, one receiver type vtable load + indirect call
 *   F. virtual, 4 receiver types mixed        vtable, polymorphic site
 *   G. interface through Ref<I>               itab dispatch
 *   H. bound method in a Func<int(int)>       Func call
 * C and D are the rows -fno-devirt changes; compare:
 *   classyc -I include -O2 cy-bench/bench-oop-dispatch.cy -eg
 *   classyc -I include -O2 -fno-devirt cy-bench/bench-oop-dispatch.cy -eg
 * Absolute numbers are load-sensitive; compare ratios from interleaved runs.
 */
#include <stdio.h>
#include <time.h>

#ifndef BENCH_N
#define BENCH_N 100000000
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

int c_cost(int rate, int k) { return k * rate + 1; }

interface Priced { int Cost(int k); }

class Flat { int Rate; int Cost(int k) { return k * Rate + 1; } };   /* non-virtual */

class Tariff {
    int Rate;
    virtual int Cost(int k) { return k * Rate + 1; }
    virtual int Fee(int k) { return k * Rate + 1; }       /* never overridden */
};
class Peak : Tariff { override int Cost(int k) { return k * Rate + 2; } };
class Night : Tariff { override int Cost(int k) { return k * Rate + 3; } };
class Promo : Tariff { override int Cost(int k) { return k * Rate + 4; } };
class Fixed : Peak { sealed override int Cost(int k) { return k * Rate + 5; } };

class Meter impl Priced { int Rate; int Cost(int k) { return k * Rate + 1; } };

void row(const char *name, double ms, long n) {
    printf("  %-34s %8.1f ms  %6.2f ns/call\n", name, ms, ms * 1.0e6 / n);
}

int main() {
    long n = BENCH_N, s, want;
    double t0;
    printf("=== OOP dispatch bench  (N=%ld) ===\n", n);

    /* every body sums k * 3 + c over k = i & 7 */
    long sumk = 0;
    for (long i = 0; i < n; i++) sumk += i & 7;
    long base = sumk * 3;

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += c_cost(3, (int)(i & 7));
    row("A. C function", now_ms() - t0, n);
    expect(s, base + n, "A");

    Flat *fl = new Flat(); fl.Rate = 3;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += fl.Cost((int)(i & 7));
    row("B. non-virtual method", now_ms() - t0, n);
    expect(s, base + n, "B");

    Tariff *tf = new Tariff(); tf.Rate = 3;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += tf.Fee((int)(i & 7));
    row("C. virtual, never overridden", now_ms() - t0, n);
    expect(s, base + n, "C");

    Fixed *fx = new Fixed(); fx.Rate = 3;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += fx.Cost((int)(i & 7));
    row("D. sealed override, leaf type", now_ms() - t0, n);
    expect(s, base + 5 * n, "D");

    Tariff *one = new Peak(); one.Rate = 3;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += one.Cost((int)(i & 7));
    row("E. virtual, overridden, 1 type", now_ms() - t0, n);
    expect(s, base + 2 * n, "E");

    Tariff *mix[4];
    mix[0] = new Tariff(); mix[1] = new Peak(); mix[2] = new Night(); mix[3] = new Promo();
    for (int j = 0; j < 4; j++) mix[j].Rate = 3;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += mix[i & 3].Cost((int)(i & 7));
    row("F. virtual, 4 types mixed", now_ms() - t0, n);
    want = 0;
    for (long i = 0; i < n; i++) want += (i & 7) * 3 + 1 + (i & 3);
    expect(s, want, "F");

    Meter m; m.Rate = 3;
    Ref<Priced> rp = &m;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += rp.Cost((int)(i & 7));
    row("G. interface, Ref<I>", now_ms() - t0, n);
    expect(s, base + n, "G");

    Func<int(int)> bound = fl.Cost;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += bound((int)(i & 7));
    row("H. bound method, Func<int(int)>", now_ms() - t0, n);
    expect(s, base + n, "H");

    delete fl; delete tf; delete fx; delete one;
    for (int j = 0; j < 4; j++) delete mix[j];
    if (failures > 0) { printf("FAILURES: %d\n", failures); return 1; }
    printf("OK\n");
    return 0;
}
