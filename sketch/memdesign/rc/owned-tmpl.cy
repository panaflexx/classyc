#include <stdio.h>
#include "list.h"
class Box { int V; Box (int v) { V = v; } ~Box () { printf ("~Box %d\n", V); } };
typedef Box *BoxP;
class Maker<T> {
  static List<owned T*>* Make (int n) {
    List<owned T*>* r = new List<owned T*> ();
    for (int i = 0; i < n; i++) r->Add (new T (i));
    return r;
  }
};
class Holder { List<owned BoxP>* Items; Holder () { Items = new List<owned BoxP> (); } ~Holder () { delete Items; } };
int main () {
  List<owned Box*>* l = Maker<Box>.Make (2);
  delete l;
  Holder *h = new Holder ();
  h->Items->Add (new Box (7));
  delete h;
  return 0;
}
