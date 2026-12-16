#include <stdio.h>
int main() {
  long t = 0;
  for (int i = 0; i < 10; i++) { dict d = { "n": 1 }; t += (int) d.n; }
  printf("%ld\n", t);
  return 0;
}
