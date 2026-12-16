#include <stdio.h>
int main() {
  dict cfg = { "host": "localhost", "tags": ["a", "b"] };
  dict t = cfg.tags;
  cfg["tags"] = 5;
  String s = json(t);
  printf("after overwrite: [%s]\n", s);
  delete cfg;
  return 0;
}
