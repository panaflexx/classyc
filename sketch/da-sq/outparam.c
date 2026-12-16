#include <stdio.h>
#include <stdlib.h>
typedef struct { int x; } Pg;
static Pg g = {7};
static int get (int n, Pg **pp) { *pp = &g; return n; }
int main (void) {
  Pg *p;
  int rc = get (1, &p);
  Pg *q;
  q = malloc (sizeof (*q));     /* sizeof's operand is not evaluated */
  q->x = 2;
  printf ("%d %d %d\n", rc, p->x, q->x);
  free (q);
  return 0;
}
