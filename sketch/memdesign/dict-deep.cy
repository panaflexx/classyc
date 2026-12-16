#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main() {
  int n = 1000000;
  char *buf = malloc(2 * n + 1);
  memset(buf, '[', n); memset(buf + n, ']', n); buf[2 * n] = 0;
  dict d = json((String) buf);
  printf("parsed\n");
  delete d;
  printf("freed\n");
  return 0;
}
