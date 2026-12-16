#include <stdio.h>
#include <malloc.h>
#include "list.h"
int main() {
  auto xs = List<String>();
  for (int i = 0; i < 100000; i++) xs.Add(f"k{i}");
  long total = 0;
  for (int r = 0; r < 20; r++)
    for (int i = 0; i < xs.Count(); i++) { String s = xs[i]; total += s.Length(); }
  struct mallinfo2 mi = mallinfo2();
  printf("coll reads: total=%ld in use %zu KB\n", total, mi.uordblks / 1024);
  return 0;
}
