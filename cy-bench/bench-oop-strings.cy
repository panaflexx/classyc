/* bench-oop-strings.cy — the cost of String ownership (copy on read).
 *
 * Fields own their Strings; a local read from a field or global, and a
 * String returned from a function, is a private copy (c2m_str_clone).
 * Globals keep their own copy of what is stored in them.
 *   A. strlen (obj.Name)              use in place: no copy
 *   B. String s = obj.Name            copy per read
 *   C. String s = obj.GetName ()      copy on return (and on read)
 *   D. g = obj.Name  (String global)  global store: copy + free the old one
 *   E. obj.Name = s                   field store: own + drop the old one
 *   F. String t = obj.Name, 1 KB       B with a 1 KB String (N/20 times)
 *
 *   classyc -I include -O2 cy-bench/bench-oop-strings.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include <time.h>

#ifndef BENCH_N
#define BENCH_N 5000000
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

class Person {
    String Name;
    String GetName() { return Name; }
};

String g_name;

int main() {
    long n = BENCH_N, s;
    double t0;
    printf("=== String ownership bench  (N=%ld) ===\n", n);

    Person *p = new Person();
    p.Name = "Ada Lovelace 1815";                 /* 17 chars */
    long len = 17;

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) s += strlen(p.Name);
    row("A. strlen (obj.Name), no copy", now_ms() - t0, n);
    expect(s, len * n, "A");

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) { String t = p.Name; s += strlen(t); }
    row("B. String t = obj.Name", now_ms() - t0, n);
    expect(s, len * n, "B");

    s = 0; t0 = now_ms();
    for (long i = 0; i < n; i++) { String t = p.GetName(); s += strlen(t); }
    row("C. String t = obj.GetName ()", now_ms() - t0, n);
    expect(s, len * n, "C");

    t0 = now_ms();
    for (long i = 0; i < n; i++) g_name = p.Name;
    row("D. String global = obj.Name", now_ms() - t0, n);
    expect(strlen(g_name), len, "D");

    String a = "first value", b = "second value!";
    t0 = now_ms();
    for (long i = 0; i < n; i++) p.Name = (i & 1) ? a : b;
    row("E. obj.Name = local", now_ms() - t0, n);
    expect(strlen(p.Name), 11, "E");

    char big[1025];
    memset(big, 'x', 1024); big[1024] = 0;
    p.Name = big;
    long nf = n / 20;
    s = 0; t0 = now_ms();
    for (long i = 0; i < nf; i++) { String t = p.Name; const char *c = t; s += c[i & 1023] == 'x'; }
    row("F. String t = obj.Name, 1 KB (N/20)", now_ms() - t0, nf);
    expect(s, nf, "F");

    delete p;
    if (failures > 0) { printf("FAILURES: %d\n", failures); return 1; }
    printf("OK\n");
    return 0;
}
