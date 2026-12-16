#include <stdio.h>
#include "list.h"
class Box { int V; Box (int v) { V = v; } };
void look (Box *b) { printf ("%d\n", b.V); }
void take (owned Box *b) { delete b; }
int main () {
  Box *a = new Box (1);
  look (move a);                 /* warns: borrows */
  Box *b = new Box (2);
  take (move b);                 /* fine */
  List<Box*> *l = new List<Box*> ();
  Box *c = new Box (3);
  l->Add (move c);               /* warns: List<Box*> borrows */
  delete l;
  return 0;
}
