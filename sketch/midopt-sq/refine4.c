#include <stdio.h>
int g;
static int use (int *p) { return *p; }
int main (void) {
  int a[4] = {0, 1, 2, 3};
  int i, j;
  for (i = 0; i <= 3; i++)
    for (j = 0; j < 3; j++)
      if (i > j && use (&a[j]) != 9) g++;
  printf ("%d\n", g);
  return 0;
}
