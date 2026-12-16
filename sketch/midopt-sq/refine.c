#include <stdio.h>
int g;
int main (void) {
  int i, j;
  for (i = 0; i <= 3; i++)
    for (j = 0; j < 3; j++)
      if (i < j && j > 0) g++;
  printf ("%d\n", g);
  return 0;
}
