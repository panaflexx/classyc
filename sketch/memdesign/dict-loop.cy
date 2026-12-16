#include <stdio.h>
#include <stdlib.h>
#include <malloc.h>
int main() {
  for (int i = 0; i < 200000; i++) {
    dict d = { "host": "localhost", "port": 8080, "tags": ["a", "b"] };
    d["n"] = i;
  }
  struct mallinfo2 mi = mallinfo2();
  printf("dict loop: in use %zu KB\n", mi.uordblks / 1024);
  return 0;
}
