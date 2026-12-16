#include <stdio.h>
#include <string.h>
typedef Func<String(String)> StrOp;
int main () {
  String name = "ann";
  StrOp hello = s => s + "-" + name;
  printf ("%s\n", (char *) hello ("hi"));
  return 0;
}
