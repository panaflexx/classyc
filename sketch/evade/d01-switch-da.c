/* switch cases are separate entries from the dispatch: an assignment in
   one case does not initialize the variable for the next */
#include <stdio.h>
int f (int op, int pre) {
  int *p;
  int x = 0;
  if (pre) p = &x;
  switch (op) {
  case 1: p = &x; *p = 1; break;
  case 2: *p = 2; break;   /* possibly uninitialized: pre may be 0 */
  case 3: *p = 3; break;
  }
  return x;
}
int main (void) { printf ("%d\n", f (1, 1)); return 0; }
