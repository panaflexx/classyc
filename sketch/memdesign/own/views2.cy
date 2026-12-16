#include <stdio.h>
int main(int argc, char **argv) {
  dict cfg = { "tags": ["a"], "n": 1 };
  defer delete cfg;
  dict tags = cfg.tags;
  delete tags;                    // ERROR: delete of a view
  dict b = cfg;
  defer delete b;                 // ERROR: deferred delete of a view
  dict t2 = cfg.tags;
  if (argc > 3) cfg.tags = 1;     // replaced on one path only
  printf("%s\n", json(t2));       // no error: may be fine
  t2 = cfg.n;                     // re-pointed
  cfg.tags = 2;
  printf("%d\n", (int) t2);       // fine: t2 now views cfg.n
  for (int i = 0; i < 3; i++) {
    dict k = { "v": i };
    dict kv = k.v;
    printf("%d\n", (int) kv);
    delete k;                     // kv dead after this, not used again: fine
  }
  return 0;
}
