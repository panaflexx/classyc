#include <stdio.h>
int f(String qs) {
  auto pairs = qs.Split("&");
  int n = 0;
  for (auto p in pairs) n++;
  return n;
}
int main() { return f("a&b") - 2; }
