#include <stdio.h>
#include <malloc.h>
int main() {
  for (int i = 0; i < 200000; i++) { dict d = { "host": "localhost", "n": 1 }; d["n"] = i; }
  struct mallinfo2 mi = mallinfo2();
  printf("in use %zu KB\n", mi.uordblks / 1024);
  return 0;
}
