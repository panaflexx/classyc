#include <stdio.h>
#include "list.h"
String label (int i) { return (String) "item#" + i; }
int main () {
  List<String> *a = new List<String> ();
  for (int i = 0; i < 10; i++) { String s = label (i); a->Add (detach s); }
  delete a;
  List<String> *b = new List<String> ();
  for (int i = 0; i < 10; i++) { String s = label (i); b->Add (s); }
  delete b;
  return 0;
}
