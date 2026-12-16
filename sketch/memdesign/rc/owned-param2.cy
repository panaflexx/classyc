#include <stdio.h>
class Box { int V; Box (int v) { V = v; } ~Box () { printf ("~Box %d\n", V); } };
void take (owned Box *b) { delete b; }
void look (Box *b) { printf ("look %d\n", b.V); }
int lend_only () {
  Box *a = new Box (1);
  look (a);                 /* lent: a is still ours */
  return 0;                 /* WARN: leak */
}
int take_without_move () {
  Box *a = new Box (2);
  take (a);                 /* ERROR: write move a */
  return 0;
}
int use_after_move () {
  Box *a = new Box (3);
  take (move a);
  return a.V;               /* ERROR: moved */
}
int main () { lend_only (); return 0; }
