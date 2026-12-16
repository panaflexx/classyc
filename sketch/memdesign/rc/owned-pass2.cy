#include <stdio.h>
class R { int v; R (int x) { this.v = x; } ~R () { printf ("~R %d\n", this.v); } };
static R *keep;
static void show (R *r) { keep = r; printf ("show %d\n", r->v); }
int main () {
  { owned R *q = new R (1); show (q); }
  return 0;
}
