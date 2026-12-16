#include <stdio.h>
int main(void) {
  volatile double a = 1.5e19, b = 9223372036854775807.0, c = 12345.9, d = 18446744073709549568.0;
  volatile float f = 1.0e19f; volatile long double l = 1.7e19L;
  unsigned long long r[6] = {a, b, c, d, f, l};
  for (int i = 0; i < 6; i++) printf("%llu\n", r[i]);
  return 0;
}
