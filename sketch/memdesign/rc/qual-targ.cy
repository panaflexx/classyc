#include <stdio.h>
#include "list.h"
int main () {
  List<const char *> *l = new List<const char *> ();
  l->Add ("x");
  printf ("%s %d\n", l->Get (0), l->Count ());
  delete l;
  return 0;
}
