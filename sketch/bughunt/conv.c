#include <stdio.h>
unsigned long long f2ull(float f) { return (unsigned long long) f; }
unsigned long long d2ull(double d) { return (unsigned long long) d; }
unsigned long long ld2ull(long double d) { return (unsigned long long) d; }
int main(void) {
  float f1 = (float) ((~0ULL) >> 1), f2 = (float) ~((~0ULL) >> 1);
  printf("f2ull %llx %llx\n", f2ull(f1), f2ull(f2));
  printf("d2ull %llx %llx\n", d2ull((double) ((~0ULL) >> 1)), d2ull((double) ~((~0ULL) >> 1)));
  printf("ld2ull %llx %llx\n", ld2ull((long double) ((~0ULL) >> 1)), ld2ull((long double) ~((~0ULL) >> 1)));
  printf("ld2ull small %llx %llx\n", ld2ull(0.999), ld2ull(1.99));
  return 0;
}
