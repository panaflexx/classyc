/* bench-oop-exceptions.cy — exception costs (OOP 2 / 3d).
 *
 *   A. call with no try                     baseline
 *   B. try { call } catch, nothing thrown   the cost of entering a try
 *   C. throw + catch in the same function
 *   D. throw 3 frames down, caught above    unwinding through frames
 *   E. catch by a derived type, rethrow,    filter by class, rethrow,
 *      outer catch + finally                finally
 *   F. built-in error: null dereference     NullException from a runtime check
 *
 *   classyc -I include -O2 cy-bench/bench-oop-exceptions.cy -eg
 */
#include <stdio.h>
#include <time.h>

#ifndef BENCH_N
#define BENCH_N 1000000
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
    printf("  %-40s %8.1f ms  %7.1f ns/op\n", name, ms, ms * 1.0e6 / n);
}

class BadInput : Exception { int Code; BadInput(String m, int code) : base(m) { Code = code; } };

int work(int x) { return x * 2 + 1; }
int fail_at(int depth, int x) {
    if (depth == 0) throw new BadInput("bad", x);
    return fail_at(depth - 1, x) + 1;
}
class Box { int V; };
Box *g_missing = NULL;          /* a global, so midopt can't prove it null */

int main() {
    long n = BENCH_N, s;
    double t0;
    printf("=== exception bench  (N=%ld) ===\n", n);

    s = 0; t0 = now_ms();
    for (long i = 0; i < n * 10; i++) s += work((int)(i & 7));
    row("A. plain call", now_ms() - t0, n * 10);
    long want = s;

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) {
        try { s += work((int)(i & 7)); } catch (Exception e) { s = -1; }
    }
    row("B. try/catch, nothing thrown", now_ms() - t0, n);
    expect(s, want / 10, "B");

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) {
        try { throw new BadInput("x", 1); } catch (BadInput e) { s += e.Code; }
    }
    row("C. throw + catch, same function", now_ms() - t0, n);
    expect(s, n, "C");

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) {
        try { s += fail_at(3, 2); } catch (BadInput e) { s += e.Code; }
    }
    row("D. throw 3 frames down", now_ms() - t0, n);
    expect(s, 2 * n, "D");

    long fin = 0;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) {
        try {
            try { fail_at(1, 3); }
            catch (BadInput e) { s += e.Code; throw; }
            finally { fin++; }
        } catch (Exception e) { s += 1; }
    }
    row("E. typed catch + rethrow + finally", now_ms() - t0, n);
    expect(s, 4 * n, "E");
    expect(fin, n, "E finally");

    Box *none = g_missing;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) {
        try { s += none.V; } catch (NullException e) { s += 1; }
    }
    row("F. null dereference -> NullException", now_ms() - t0, n);
    expect(s, n, "F");

    if (failures > 0) { printf("FAILURES: %d\n", failures); return 1; }
    printf("OK\n");
    return 0;
}
