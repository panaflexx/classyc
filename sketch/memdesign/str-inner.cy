#include <stdio.h>
#include <malloc.h>
int main() {
  long total = 0;
  for (int i = 0; i < 1000000; i++) {
    String t = f"item {i}";
    total += t.Length();
  }
  struct mallinfo2 mi = mallinfo2();
  printf("inner loop: total=%ld in use %zu KB\n", total, mi.uordblks / 1024);
  return 0;
}
