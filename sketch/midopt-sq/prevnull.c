#include <stdio.h>
#include <stdlib.h>
typedef struct N { struct N *next; int v; } N;
typedef struct { int x; } Pg;
static int alloc_pg (Pg **pp) { static Pg g = {7}; *pp = &g; return 0; }
int main (void) {
  N a[3], *prev = NULL;
  for (int i = 0; i < 3; i++) {
    a[i].v = i; a[i].next = NULL;
    if (i > 0) prev->next = &a[i];
    prev = &a[i];
  }
  Pg *p = 0;
  alloc_pg (&p);
  printf ("%d %d\n", a[0].next->next->v, p->x);
  return 0;
}
