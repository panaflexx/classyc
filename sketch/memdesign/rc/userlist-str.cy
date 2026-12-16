#include <stdio.h>
#include <stdlib.h>
class Bag<T> {
  T *data; int n;
  Bag () { this.data = (T *) malloc (sizeof (T) * 8); this.n = 0; }
  void Add (T x) { this.data[this.n++] = x; }
  T Get (int i) { return this.data[i]; }
};
void fill (Bag<String> *b) {
  for (int i = 0; i < 3; i++) {
    String s = f"item-{i}";
    b->Add (s);
  }
}
int main () {
  Bag<String> *b = new Bag<String> ();
  fill (b);
  String junk = "";
  for (int i = 0; i < 1000; i++) junk = f"{i}-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx";
  for (int i = 0; i < 3; i++) printf ("%s\n", b->Get (i));
  return 0;
}
