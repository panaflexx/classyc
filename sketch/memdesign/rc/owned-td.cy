#include <stdio.h>
#include "list.h"
class Box { int V; Box (int v) { V = v; } ~Box () { printf ("~Box %d\n", V); } };
typedef Box *BoxP;
int main () { List<owned BoxP>* l = new List<owned BoxP> (); printf ("owns %d\n", l->_owns_ptrs); l->Add (new Box (7)); delete l; return 0; }
