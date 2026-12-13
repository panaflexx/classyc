#include <stdio.h>
class P { int X; int Y; P() { X = -1; Y = -1; } };
int main() {
  P *h = new P { X = 1, Y = 2 };
  P *h2 = new P() { X = 3 };
  P v = P() { X = 5 };
  printf("%d,%d %d,%d %d,%d\n", h->X, h->Y, h2->X, h2->Y, v.X, v.Y);
  delete h; delete h2;
  return 0;
}
