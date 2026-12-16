#include <stdio.h>
int g;
int main (int argc, char **argv) {
  int *p, *q, *r;
  if (argc > 5) q = &g;
  g += *q;                                   /* possible: only one branch writes q */
  for (int i = 0; i < argc; i++) { if (i == 3) r = &g; }
  g += *r;                                   /* possible: the loop may not write r */
  g += *p;                                   /* definite */
  return g;
}
