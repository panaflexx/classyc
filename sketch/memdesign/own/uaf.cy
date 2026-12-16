#include <stdio.h>
int main() {
  dict d = { "port": 1 };
  delete d;
  printf("%d\n", (int) d.port);
  return 0;
}
