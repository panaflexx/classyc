/* Shared timing / memory helpers for the String arena benchmarks. */
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <malloc.h>
#include <sys/resource.h>
double now_ms() { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000.0 + t.tv_nsec / 1e6; }
long live_kb() { struct mallinfo2 m = mallinfo2(); return (long) (m.uordblks / 1024); }
long peak_kb() { struct rusage u; getrusage(RUSAGE_SELF, &u); return u.ru_maxrss; }
void report(const char *name, double ms, long check) {
    printf("%-28s %9.1f ms  peak %7ld KB  live %7ld KB  [check %ld]\n", name, ms, peak_kb(), live_kb(), check);
}
