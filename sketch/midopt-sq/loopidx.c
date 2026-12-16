#include <stdio.h>
int f (int nOld, int nNew) {
  int pg[5] = {10, 20, 30, 40, 50}, s = 0, i;
  for (i = 0; i < nNew; i++) {
    if (i < nOld) s += pg[i];
    else s += pg[i - 1];
  }
  return s;
}
int main (void) { printf ("%d\n", f (1, 3)); return 0; }
