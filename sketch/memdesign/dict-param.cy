#include <stdio.h>
void consume(dict d) { delete d; }
int main() {
  dict cfg = { "host": "localhost" };
  consume(cfg);
  printf("%s\n", json(cfg));  // use after free in the callee
  return 0;
}
