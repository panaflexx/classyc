#include <stdio.h>
#include <time.h>
class Door { String State; int N; };
static double now() { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return ts.tv_sec + ts.tv_nsec * 1e-9; }
int main() {
  Door *d = new Door();
  d.State = f"closed{1}";
  long total = 0; int n = 20000000;
  double t0 = now();
  for (int i = 0; i < n; i++) { int k = d.N; total += k + 7; }
  double t1 = now();
  for (int i = 0; i < n; i++) { String s = d.State; total += ((char *) s)[0]; }
  double t2 = now();
  for (int i = 0; i < n; i++) { total += ((char *) d.State)[0]; }
  double t3 = now();
  printf("int field %.2f ns, String field into local %.2f ns, String field inline %.2f ns (%ld)\n",
         (t1-t0)*1e9/n, (t2-t1)*1e9/n, (t3-t2)*1e9/n, total);
  delete d;
  return 0;
}
