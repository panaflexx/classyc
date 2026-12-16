#include <stdlib.h>
#include <stdio.h>
int mk (void) {
  char *s = malloc (8);
  int k = atoi (s);
  free (s);
  return k;
}
int main (void) { return mk (); }
