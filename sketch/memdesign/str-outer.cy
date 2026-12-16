#include <stdio.h>
#include <malloc.h>
int main() {
  String last = "";
  for (int i = 0; i < 1000000; i++) {
    String t = f"item {i}";
    last = t;                 // assigning an outer String disables per-iteration release
  }
  struct mallinfo2 mi = mallinfo2();
  printf("outer-assign loop: last=%s in use %zu KB\n", last, mi.uordblks / 1024);
  return 0;
}
