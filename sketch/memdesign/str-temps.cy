#include <stdio.h>
#include <time.h>
static double now() { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return ts.tv_sec + ts.tv_nsec * 1e-9; }
int main() {
  String a = f"alpha{1}"; String b = f"beta{2}";
  long total = 0; int n = 5000000;
  double t0 = now();
  for (int i = 0; i < n; i++) { String s = a + "-" + b; total += s.Length(); }
  double t1 = now();
  for (int i = 0; i < n; i++) { total += (a + "-" + b + "-" + a).Length(); }
  double t2 = now();
  for (int i = 0; i < n; i++) { if (a == b) total++; total += a.Length(); }
  double t3 = now();
  printf("a+\"-\"+b into local %.1f ns; 4-piece temp chain %.1f ns; no-alloc ops %.1f ns (%ld)\n",
         (t1-t0)*1e9/n, (t2-t1)*1e9/n, (t3-t2)*1e9/n, total);
  return 0;
}
