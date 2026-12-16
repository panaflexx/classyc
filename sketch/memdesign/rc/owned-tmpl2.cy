#include <stdio.h>
#include "list.h"
class Box { int V; Box (int v) { V = v; } ~Box () { printf ("~Box %d\n", V); } };
class Maker<T> {
  static List<owned T*>* Make (int n) {
    List<owned T*>* r = new List<owned T*> ();
    printf ("owns %d\n", r->_owns_ptrs);
    for (int i = 0; i < n; i++) r->Add (new T (i));
    return r;
  }
};
int main () { List<owned Box*>* l = Maker<Box>.Make (2); printf ("owns %d\n", l->_owns_ptrs); delete l; return 0; }
