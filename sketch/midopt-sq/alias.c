#include <stdio.h>
int a[4];
void set (int *x) { *x = 2; }
int main (int argc, char **argv) {
  int k = 0;
  int *pk = &k;
  *pk = 3;
  a[k] = 1;          /* k is 3: in range, no warning */
  int j = 0;
  set (&j);
  a[j] = 1;          /* j is 2: in range */
  int m = 0, *pm = &m;
  for (int i = 0; i < argc; i++) *pm = 2;
  a[m - 1] = 1;      /* m is 2 if the loop ran: not definite */
  printf ("%d %d %d\n", a[3], a[2], a[1]);
  return 0;
}
