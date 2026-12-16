#include <stdio.h>
#include <string.h>
#include "list.h"
int cmp (String a, String b) { return strcmp (a, b); }
int main () {
  List<String> *l = new List<String> ();
  for (int i = 0; i < 20; i++) l->Add (f"k{(i * 7) % 20}");
  l->Sort (cmp);
  l->Reverse ();
  printf ("%s %s\n", (char *) l->Get (0), (char *) l->Get (19));
  delete l;
  return 0;
}
