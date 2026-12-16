#include <stdio.h>
#include "list.h"
int main() {
  List<int>* src = new List<int>{ 10, 20, 30 };
  auto a = src->Slice(0, 2);
  List<int> b = src->Filter((int x) => x > 10);
  auto v = List<int>();
  auto c = v.Slice(0, 0);
  printf("%d %d %d\n", a.Count(), b.Count(), c.Count());
  delete src;
  return 0;
}
