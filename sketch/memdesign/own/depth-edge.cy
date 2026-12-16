#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <malloc.h>
static String nest(int n) {
  char *b = malloc(2 * n + 1); defer free(b);
  memset(b, '[', n); memset(b + n, ']', n); b[2 * n] = 0;
  return (String) b;
}
int main() {
  dict ok = json(nest(512));
  defer delete ok;
  dict over = json(nest(513));
  defer delete over;
  printf("512 deep: %s, 513 deep: %s\n", ok != 0 ? "parsed" : "null", over != 0 ? "parsed" : "null");
  String doc = "{\"a\": [1, 2, {\"b\": [\"x\", {\"c\": null}], \"d\": 2.5}], \"e\": {\"f\": true}}";
  struct mallinfo2 m0 = mallinfo2();
  for (int i = 0; i < 100000; i++) { dict d = json(doc); delete d; }
  for (int i = 0; i < 1000; i++) { dict d = json(nest(500)); delete d; }
  struct mallinfo2 m1 = mallinfo2();
  printf("growth after 101000 parse+delete: %ld KB\n", (long) (m1.uordblks - m0.uordblks) / 1024);
  return 0;
}
