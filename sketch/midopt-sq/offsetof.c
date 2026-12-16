#include <stdio.h>
typedef struct { int a; long b; void (*x) (void); } M;
static long off (long o) { return o; }
int main (void) {
  printf ("%ld\n", off ((long) (&((M *) 0)->x)));
  return 0;
}
