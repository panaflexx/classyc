/* bench-oop-properties.cy — cost of properties (OOP 5b).
 *
 * Accessors are methods (__get_P / __set_P); a getter that only reads is
 * inlined at -O2, a setter (it writes the object) at -O3.  Each row does the
 * same work as the field baseline above it:
 *   A. field read                         baseline
 *   B. auto-property read  { get; set; }   inlined getter
 *   C. getter method GetX ()              the same, spelled as a method
 *   D. computed read  P => a * b
 *   E. field write                        baseline
 *   F. auto-property write                setter call (-O2) / inlined (-O3)
 *   G. validating setter  set { if ... }
 *   H. compound  obj.P += k               getter + setter
 *   I. virtual property, never overridden devirtualized, inlined
 *   J. virtual property, 2 types mixed    vtable call
 *   K. interface property via Ref<I>      itab call
 *
 *   classyc -I include -O2 cy-bench/bench-oop-properties.cy -eg
 *   classyc -I include -O3 cy-bench/bench-oop-properties.cy -eg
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
void row(const char *name, double ms, long n) {
    printf("  %-38s %8.1f ms  %6.2f ns/op\n", name, ms, ms * 1.0e6 / n);
}

interface Sized { int Size { get; } }

class Point {
    int x;
    int X { get; set; }
    int GetX() { return X; }
    int Y { get; set; } = 3;
    int Area => X * Y;
    int clamped;
    int Clamped { get { return clamped; } set { if (value < 0) value = 0; clamped = value; } }
};

class Shape impl Sized {
    virtual int Size => 1;
    virtual int Sides => 4;        /* never overridden: devirtualized */
};
class Tri : Shape { override int Size => 2; };

int main() {
    long n = BENCH_N, s;
    double t0;
    printf("=== property bench  (N=%ld) ===\n", n);

    Point *p = new Point();
    p.x = 2; p.X = 2;

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += p.x;
    row("A. field read", now_ms() - t0, n);
    expect(s, 2 * n, "A");

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += p.X;
    row("B. auto-property read", now_ms() - t0, n);
    expect(s, 2 * n, "B");

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += p.GetX();
    row("C. getter method GetX ()", now_ms() - t0, n);
    expect(s, 2 * n, "C");

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += p.Area;
    row("D. computed read (X * Y)", now_ms() - t0, n);
    expect(s, 6 * n, "D");

    t0 = now_ms();
    for (long i = 0; i < n; i++) p.x = (int) (i & 7);
    row("E. field write", now_ms() - t0, n);
    expect(p.x, (n - 1) & 7, "E");

    t0 = now_ms();
    for (long i = 0; i < n; i++) p.X = (int) (i & 7);
    row("F. auto-property write", now_ms() - t0, n);
    expect(p.X, (n - 1) & 7, "F");

    t0 = now_ms();
    for (long i = 0; i < n; i++) p.Clamped = (int) (i & 7) - 2;
    row("G. validating setter", now_ms() - t0, n);
    expect(p.Clamped, ((n - 1) & 7) - 2 < 0 ? 0 : ((n - 1) & 7) - 2, "G");

    p.X = 0;
    t0 = now_ms();
    for (long i = 0; i < n; i++) p.X += 1;
    row("H. compound obj.P += 1", now_ms() - t0, n);
    expect(p.X, n, "H");

    Shape *sh = new Shape();
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += sh.Sides;
    row("I. virtual, never overridden", now_ms() - t0, n);
    expect(s, 4 * n, "I");

    Shape *mix[2];
    mix[0] = new Shape(); mix[1] = new Tri();
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += mix[i & 1].Size;
    row("J. virtual, 2 types mixed", now_ms() - t0, n);
    expect(s, 3 * (n / 2), "J");

    Tri tri;
    Ref<Sized> rs = &tri;
    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += rs.Size;
    row("K. interface property, Ref<I>", now_ms() - t0, n);
    expect(s, 2 * n, "K");

    delete p; delete sh; delete mix[0]; delete mix[1];
    if (failures > 0) { printf("FAILURES: %d\n", failures); return 1; }
    printf("OK\n");
    return 0;
}
