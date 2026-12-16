#include <stdio.h>
Func<int()> counter () {
  dict st = { "n": 0 };
  st = { "n": 10, "pad": [1, 2, 3] };
  dict view = st.pad;
  return () => { st.n = (int) st.n + 1; return (int) st.n + (int) view.Length (); };
}
int main () {
  Func<int()> f = counter ();
  dict junk;
  for (int i = 0; i < 100; i++) junk = { "a": [i, i, i, i] };
  f (); f ();
  printf ("%d\n", f ());
  return 0;
}
