#include <stdio.h>
class R { int v; R (int x) { this.v = x; } ~R () { printf ("~R %d\n", this.v); } };
static void show (R *r) { printf ("show %d\n", r->v); }
int main () {
  { owned R *q = new R (1); show (q); }
  { owned R *q = new R (2); printf ("x %d\n", q->v); }
  return 0;
}
