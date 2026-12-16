#include <stdio.h>
class Holder { dict D; };
void keep(dict d);
dict pass(int n) { dict d = { "n": 1 }; return d; }
int main() {
  Holder *h = new Holder();
  defer delete h;
  dict a = { "x": 1 };
  h.D = a;                       // stored in a field: escapes, no warning
  dict b = pass(2);              // not a literal: untracked
  dict c = { "y": 2 };
  printf("%d %s %d\n", (int) c.y, json(c), c.Length());   // reads only: still a leak
  return 0;
}
void keep(dict d) {}
