#include <stdio.h>
int main(int argc, char **argv) {
  dict d = { "port": 1 };
  if (argc > 5) delete d;
  delete d;
  return 0;
}
