#include <stdio.h>
int mk(int host = 1, int port = 2) { return host * 100 + port; }
class E { int H; int Port; E(int h = 1, int port = 2) { H = h; Port = port; } };
int main() {
  printf("free fn named: %d\n", mk(port = 9000));
  E *e = new E(port = 9000);
  printf("ctor named: H=%d Port=%d\n", e->H, e->Port);
  int port = 5;
  E *e2 = new E(port = 7);
  printf("ctor named w/ local: H=%d Port=%d local=%d\n", e2->H, e2->Port, port);
  delete e; delete e2;
  return 0;
}
