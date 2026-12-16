/* REQUIRES: -ffibers */
#include <stdio.h>
#include <chan.h>
void producer (Chan<dict> *c) {
  for (int i = 0; i < 1000; i++) {
    dict d = { "i": i, "tags": ["x", "y"] };
    c->Send (d);
  }
  c->Close ();
}
int main () {
  Chan<dict> *c = new Chan<dict> (4);
  go producer (c);
  long sum = 0;
  dict last;
  for (;;) {
    dict d;
    if (!c->Recv (&d)) break;
    sum += (long) d.i;
    last = d.tags;
  }
  printf ("%ld %s\n", sum, json (last));
  delete c;
  return 0;
}
