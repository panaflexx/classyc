#include <stdio.h>
class Base { virtual int Size(int n = 1) { return n; } virtual ~Base() {} };
class Big : Base { override int Size(int n = 100) { return n * 2; } };
int main() {
  Big *g = new Big();
  Base *b = g;
  printf("via Big*: %d  via Base*: %d\n", g->Size(), b->Size());
  delete g;
  return 0;
}
