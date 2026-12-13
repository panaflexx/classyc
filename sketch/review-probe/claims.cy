#include <stdio.h>
class E { int H; int Port; E(int h = 1, int port = 2) { H = h; Port = port; } };
typedef vec<int, 3> V3;
int main() {
  E *e = new E(port = 7);
  printf("H=%d Port=%d\n", e->H, e->Port);
  V3 v = V3(1, 2, 3); int i = 5;
  try { printf("%d\n", v[i]); } catch (OutOfBoundsException x) { printf("caught OOB\n"); }
  return 0;
}
