#include <stdio.h>
/* Named argument `port = 9000` vs a C assignment expression to a local `port`. */
int mk(int host = 1, int port = 2) { return host * 100 + port; }
int main() {
  int port = 5;
  int r = mk(port = 9000);
  printf("r=%d port=%d\n", r, port);
  int host = 7;
  int r2 = mk(host = 3);
  printf("r2=%d host=%d\n", r2, host);
  return 0;
}
