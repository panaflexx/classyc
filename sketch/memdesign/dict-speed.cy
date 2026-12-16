#include <stdio.h>
#include <time.h>
static double now() { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return ts.tv_sec + ts.tv_nsec * 1e-9; }
int main() {
  int n = 200000; long total = 0;
  double t0 = now();
  for (int i = 0; i < n; i++) { dict d = { "host": "localhost", "port": 8080, "tags": ["a", "b"] }; total += (int) d.port; delete d; }
  double t1 = now();
  dict cfg = { "host": "localhost", "port": 8080, "a": 1, "b": 2, "c": 3, "d": 4 };
  for (int i = 0; i < n * 10; i++) total += (int) cfg.port;
  double t2 = now();
  String js = "{\"host\": \"localhost\", \"port\": 8080, \"tags\": [\"a\", \"b\"]}";
  for (int i = 0; i < n; i++) { dict p = json(js); total += (int) p.port; delete p; }
  double t3 = now();
  for (int i = 0; i < n; i++) { dict c2 = { "x": 1 }; c2["cfg"] = cfg; total += c2.Length(); delete c2; }
  double t4 = now();
  printf("build+free 3-key %.0f ns; lookup %.1f ns; parse+free %.0f ns; store-subtree (deep copy) %.0f ns (%ld)\n",
    (t1-t0)*1e9/n, (t2-t1)*1e9/(n*10), (t3-t2)*1e9/n, (t4-t3)*1e9/n, total);
  delete cfg;
  return 0;
}
