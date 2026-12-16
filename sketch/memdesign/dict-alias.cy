#include <stdio.h>
int main() {
  dict cfg = { "host": "localhost", "tags": ["a", "b"] };
  dict t = cfg.tags;          // a view into cfg's tree
  cfg["tags"] = 5;            // replaces (frees) the old subtree
  printf("after overwrite: %s\n", json(t));   // t now points at freed memory
  dict a = { "k": 1 };
  dict b = a;                 // same pointer: a second "owner"
  delete a;
  delete b;                   // double free
  printf("done\n");
  return 0;
}
