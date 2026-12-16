#include <stdio.h>
#include <stdint.h>
static float unitnorm (float x) {
  uint32_t *ix = (uint32_t *) &x;
  *ix = (*ix & 0x80000000UL) | (0x3f800000UL);
  return x;
}
int main (void) {
  printf ("%g %g\n", unitnorm (-3.5f), unitnorm (2.0f));
  return 0;
}
