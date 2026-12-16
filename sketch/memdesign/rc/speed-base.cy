#include <stdio.h>
#include <time.h>
static double now() { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return ts.tv_sec + ts.tv_nsec * 1e-9; }
static int port_of (dict d) { return (int) d.port; }
int main() {
  int n = 200000; long total = 0;
  double t0 = now();
  for (int i = 0; i < n; i++) { dict d = { "host": "localhost", "port": 8080, "tags": ["a", "b"] }; total += (int) d.port; delete d; }
  double t1 = now();
  dict cfg = { "host": "localhost", "port": 8080, "a": 1, "b": 2, "c": 3, "d": 4, "tags": [1, 2] };
  for (int i = 0; i < n * 10; i++) total += (int) cfg.port;
  double t2 = now();
  String js = "{\"host\": \"localhost\", \"port\": 8080, \"tags\": [\"a\", \"b\"]}";
  for (int i = 0; i < n; i++) { dict p = json(js); total += (int) p.port; delete p; }
  double t3 = now();
  for (int i = 0; i < n * 10; i++) { dict t = cfg.tags; total += (int) t.Length (); }
  double t4 = now();
  for (int i = 0; i < n * 10; i++) total += port_of (cfg);
  double t5 = now();
  printf("build 3-key %.0f ns; lookup %.1f ns; parse %.0f ns; view-in-local %.1f ns; pass-param %.1f ns (%ld)\n",
    (t1-t0)*1e9/n, (t2-t1)*1e9/(n*10), (t3-t2)*1e9/n, (t4-t3)*1e9/(n*10), (t5-t4)*1e9/(n*10), total);
  return 0;
}
