#include <stdlib.h>
int g (void);
int mk (void) {
  char *p = malloc (4);
  if (g ()) goto err;
  free (p);
  return 0;
err:
  free (p);
  free (p);   /* BUG: double free */
  return 1;
}
int main (void) { return mk (); }
