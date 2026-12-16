#include <stdio.h>
#include <stdlib.h>
typedef struct { int x[4]; } B;
static void *zmalloc (int n) { return calloc (1, n); }
int main (void) {
  B *p, *q;
  int n = sizeof (*p) + 4;
  p = malloc (n);
  q = zmalloc (sizeof (*q));
  printf ("%d %d\n", n, q->x[0]);
  free (p); free (q);
  return 0;
}
