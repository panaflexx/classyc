#include <stdio.h>
typedef struct { int bt; const char *name; } Db;
int find (Db *a, int n, const char *z) {
  int i;
  Db *p = 0;
  for (i = 0; i < n; i++) {
    p = &a[i];
    if (p->bt == 0) continue;
    if (p->name[0] == z[0]) break;
  }
  if (i >= n) return -1;
  return p->bt;
}
int main (void) { Db d[2] = {{1, "a"}, {2, "b"}}; printf ("%d\n", find (d, 2, "b")); return 0; }
