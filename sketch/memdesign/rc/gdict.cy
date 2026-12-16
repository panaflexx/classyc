#include <stdio.h>
dict g = { "a": 1, "b": [1, 2] };
String gs = "lit";
int main () {
  printf ("%d\n", (int) g.a);
  g = { "c": 3 };
  gs = f"x{1}";
  return 0;
}
