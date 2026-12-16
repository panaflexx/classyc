#include <stdio.h>
dict make (int n) {
  dict d = { "n": n, "tags": ["a", "b"] };
  return d;
}
dict tags_of (int n) {
  dict d = make (n);
  return d.tags;                 /* a view of a local tree: kept alive */
}
int main () {
  dict cfg = { "host": "x", "tags": ["a", "b"], "db": { "port": 5432 } };
  dict tags = cfg.tags;
  dict same = cfg;
  cfg.tags = 5;                  /* tags keeps the old array */
  printf ("%s %s\n", json (tags), json (cfg));
  delete cfg;                    /* same still holds the tree */
  printf ("%s\n", json (same));
  dict t = tags_of (3);
  printf ("%s\n", json (t));
  dict m = make (7);
  printf ("%d\n", (int) m.n);
  for (int i = 0; i < 100000; i++) {
    dict d = { "i": i, "s": "xx" };
    dict v = d.i;
    if (i == 99999) printf ("%d\n", (int) v);
  }
  dict acc = {};
  for (int i = 0; i < 1000; i++) acc = json ("{\"k\": [1,2,3]}");
  printf ("%s\n", json (acc));
  delete cfg.tags;
  delete same.tags;
  printf ("%s\n", json (same));
  return 0;
}
