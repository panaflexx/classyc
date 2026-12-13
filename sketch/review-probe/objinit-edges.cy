#include <stdio.h>
class P { int X; int Y; P() { X = -1; Y = -1; } };
int main() {
  int X = 42;
  P a = P { X = X, Y = 2 };     /* undotted: which X is the RHS? */
  P b = P { .X = 7 };           /* Y keeps ctor value */
  printf("a=%d,%d b=%d,%d\n", a.X, a.Y, b.X, b.Y);
  return 0;
}
