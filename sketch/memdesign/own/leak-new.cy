#include <stdio.h>
int main() {
  auto big = new dict(4096);
  big["port"] = 8080;
  printf("%d\n", (int) big.port);
  return 0;
}
