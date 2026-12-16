#include <stdio.h>
int main (int argc, char **argv) {
  int a[8] = {0}, k = 2, *p = &a[0];
  for (int i = 0; i < 8; i++) a[i] = i + k;
  int s = 0;
  if (p) s += *p;
  printf ("%d %d\n", a[k], s);
  return 0;
}
