#include <stdio.h>
class Box { int V; };
void consume(Box *b) { delete b; }
int main() {
  Box *x = new Box();
  consume(x);
  printf("%d\n", x.V);
  return 0;
}
