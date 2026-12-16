#include <stdio.h>
#include <stdlib.h>
typedef struct { int a, b; } S;
static int cmp (S *x, S *y) { return x->a < y->a ? -1 : x->a > y->a; }
S a[4] = {{0, 0}, {1, 0}, {2, 0}, {3, 0}};
int main (void) {
  int i, j;
  for (i = 0; i <= 3; i++) {
    for (j = 0; j < 3; j++) {
      if (i < j && cmp (&a[i], &a[j]) != -1) abort ();
      if (i == j && cmp (&a[i], &a[j]) != 0) abort ();
      if (i > j && cmp (&a[i], &a[j]) != 1) abort ();
    }
  }
  puts ("ok");
  return 0;
}
