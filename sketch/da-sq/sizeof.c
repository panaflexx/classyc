#include <stdio.h>
#include <stdlib.h>
#include <assert.h>
typedef struct { int x[4]; } B;
int main (void) {
  B *p;
  assert (sizeof (*p) == 16);
  p = calloc (1, sizeof (*p));
  printf ("%d\n", p->x[0]);
  free (p);
  return 0;
}
