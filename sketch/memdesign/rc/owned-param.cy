#include <stdio.h>
class Box { int V; Box (int v) { V = v; } ~Box () { printf ("~Box %d\n", V); } };
void take (owned Box *b) { printf ("take %d\n", b.V); delete b; }
void look (Box *b) { printf ("look %d\n", b.V); }
int main () {
  Box *a = new Box (1);
  look (a);
  take (move a);
  take (new Box (2));
  return 0;
}
