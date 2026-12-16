#include <stdio.h>
#include "list.h"
#include "map.h"
class Box { int V; Box (int v) { V = v; } ~Box () { printf ("~Box %d\n", V); } };
int sum (List<Box*> *l) { int s = 0; for (auto b in l) s += b.V; return s; }
int main () {
  List<owned Box*> *l = new List<owned Box*> ();
  l->Add (new Box (1));
  l->Add (new Box (2));
  printf ("sum %d\n", sum (l));
  delete l;
  Map<String, owned Box*> *m = new Map<String, owned Box*> ();
  m->Set ("a", new Box (10));
  delete m;
  return 0;
}
