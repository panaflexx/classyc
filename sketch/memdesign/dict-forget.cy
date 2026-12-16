#include <stdio.h>
int main() {
  dict cfg = { "host": "localhost", "port": 8080 };
  printf("%d\n", (int) cfg.port);
  return 0;
}
