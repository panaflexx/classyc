/* bench-oop-funcs.cy — Func values and closures (OOP 4a / 4b).
 *
 * Calling:
 *   A. C function pointer                       baseline indirect call
 *   B. Func from a named function
 *   C. Func from a non-capturing lambda
 *   D. closure capturing two ints
 *   E. closure capturing an object pointer      (reads a field each call)
 *   F. bound method
 * Making (each iteration creates, calls once and drops a Func):
 *   G. closure made per iteration               env block allocated + freed
 *   H. closure stored into a class field        __func_store_ copy + free
 * Higher-order:
 *   I. compose (f, g) chain of depth 4          closure calling closures
 *   J. List<Func> pipeline of 8 stages          the "list of strategies" case
 *
 *   classyc -I include -O2 cy-bench/bench-oop-funcs.cy -eg
 */
#include <stdio.h>
#include <time.h>
#include "list.h"

#ifndef BENCH_N
#define BENCH_N 50000000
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
void row(const char *name, double ms, long n) {
    printf("  %-38s %8.1f ms  %6.2f ns/op\n", name, ms, ms * 1.0e6 / n);
}

typedef Func<int(int)> IntOp;

int add3(int x) { return x + 3; }

class Scaler { int K; int Apply(int x) { return x * K; } };
class Holder { IntOp Op; };

IntOp compose(IntOp f, IntOp g) { return x => g(f(x)); }
IntOp adder(int k) { return x => x + k; }

int main() {
    long n = BENCH_N, s;
    double t0;
    printf("=== Func / closure bench  (N=%ld) ===\n", n);

    long sumk = 0;
    for (long i = 0; i < n; i++) sumk += i & 15;

    int (*fp)(int) = add3;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += fp((int)(i & 15));
    row("A. C function pointer", now_ms() - t0, n);
    expect(s, sumk + 3 * n, "A");

    IntOp named = add3;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += named((int)(i & 15));
    row("B. Func from a named function", now_ms() - t0, n);
    expect(s, sumk + 3 * n, "B");

    IntOp lam = x => x + 3;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += lam((int)(i & 15));
    row("C. Func from a plain lambda", now_ms() - t0, n);
    expect(s, sumk + 3 * n, "C");

    int a = 1, b = 2;
    IntOp clo = x => x + a + b;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += clo((int)(i & 15));
    row("D. closure, two ints captured", now_ms() - t0, n);
    expect(s, sumk + 3 * n, "D");

    Scaler *sc = new Scaler(); sc.K = 2;
    IntOp viaobj = x => x * sc.K;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += viaobj((int)(i & 15));
    row("E. closure, object captured", now_ms() - t0, n);
    expect(s, 2 * sumk, "E");

    IntOp bound = sc.Apply;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += bound((int)(i & 15));
    row("F. bound method", now_ms() - t0, n);
    expect(s, 2 * sumk, "F");

    long m = n / 10;
    long summ = 0;
    for (long i = 0; i < m; i++) summ += i & 15;

    s = 0; t0 = now_ms();
    for (long i = 0; i < m; i++) {
        int k = (int)(i & 15);
        IntOp f = x => x + k;
        s += f(0);
    }
    row("G. make + call a closure", now_ms() - t0, m);
    expect(s, summ, "G");

    Holder *h = new Holder();
    s = 0; t0 = now_ms();
    for (long i = 0; i < m; i++) {
        h.Op = adder((int)(i & 15));
        s += h.Op(0);
    }
    row("H. closure stored into a field", now_ms() - t0, m);
    expect(s, summ, "H");

    IntOp chain = compose(compose(adder(1), adder(2)), compose(adder(3), adder(4)));
    s = 0; t0 = now_ms();
    for (long i = 0; i < m; i++) s += chain((int)(i & 15));
    row("I. compose chain, depth 4 (per call)", now_ms() - t0, m);
    expect(s, summ + 10 * m, "I");

    auto stages = new List<IntOp>();
    for (int j = 0; j < 8; j++) stages.Add(adder(j));
    s = 0; t0 = now_ms();
    for (long i = 0; i < m; i++) {
        int v = (int)(i & 15);
        for (IntOp st in stages) v = st(v);
        s += v;
    }
    row("J. List<Func> pipeline, 8 stages", now_ms() - t0, m);
    expect(s, summ + 28 * m, "J");

    delete sc; delete h; delete stages;
    if (failures > 0) { printf("FAILURES: %d\n", failures); return 1; }
    printf("OK\n");
    return 0;
}
