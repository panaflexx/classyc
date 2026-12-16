#include <stdio.h>
dict make(int n) { dict d = { "n": 1 }; d["n"] = n; return d; }
int main() {
  dict a = { "host": "localhost" };
  defer delete a;
  dict b = { "k": 1 };
  printf("%s\n", json(b));
  delete b;
  dict m = make(3);
  printf("%d\n", (int) m.n);
  delete m;
  dict outer = { "x": 1 };
  dict inner = { "y": 2 };
  outer["in"] = inner;        // stores a deep copy: inner is still ours
  delete inner;
  delete outer;
  dict v = a;                 // not an acquire: no tracking
  printf("%s\n", json(v));
  return 0;
}
