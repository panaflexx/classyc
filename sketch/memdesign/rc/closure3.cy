#include <stdio.h>
Func<int()> counter (int start) {
  dict st = { "n": start, "pad": [1, 2, 3] };
  return () => { st.n = (int) st.n + 1; return (int) st.n; };
}
Func<int()> twice (Func<int()> inner) {
  dict log = { "calls": 0 };
  return () => { log.calls = (int) log.calls + 1; inner (); return inner (); };
}
class Holder { Func<int()> F; };
Func<int()> g_keep;
int main () {
  Func<int()> a = counter (0);
  Func<int()> b = twice (a);          /* b's env holds a's env (with its dict) inline */
  printf ("%d %d\n", b (), b ());     /* the copy inside b counts separately: 2 4 */
  printf ("a alone: %d\n", a ());     /* the same dict (a reference type): 5 */
  Holder *h = new Holder ();
  h->F = counter (10);                /* a private clone */
  printf ("held: %d %d\n", h->F (), h->F ());
  g_keep = twice (counter (100));
  printf ("global: %d\n", g_keep ());
  delete h;
  Event<void(int)> ev;
  dict seen = { "sum": 0 };
  Func<void(int)> add = x => { seen.sum = (int) seen.sum + x; };
  ev += add;
  ev += x => { seen.sum = (int) seen.sum + 10 * x; };
  ev.Fire (2);
  ev -= add;
  ev.Fire (1);
  printf ("sum %d\n", (int) seen.sum);
  return 0;
}
