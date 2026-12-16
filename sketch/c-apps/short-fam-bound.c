#include <stdio.h>
#include <stdlib.h>
/* SQLite's shape: a 16-bit capacity next to a trailing array. */
typedef struct { short nAlloc; unsigned char nUsed; int a[1]; } L;
int main (void) {
  L *p = malloc (sizeof (L) + 7 * sizeof (int));
  p->nAlloc = 8;
  for (int i = 0; i < 8; i++) p->a[i] = i * i;
  printf ("%d\n", p->a[7]);
  free (p);
  return 0;
}
