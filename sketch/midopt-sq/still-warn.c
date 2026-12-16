#include <stdio.h>
#include <stddef.h>
typedef struct { int v; } T;
int g;
int main (int argc, char **argv) {
  int a[4] = {0};
  T *p = NULL;
  for (int i = 0; i < argc; i++) g += p->v;          /* p never written in the loop: warn */
  for (int i = 0; i < argc; i++) { T *q = NULL; g += q->v; }  /* fresh null each iteration: warn */
  int k = 0;
  while (g < 3) { g++; }                              /* k untouched by the loop */
  a[k - 1] = 1;                                       /* warn: -1 */
  for (int i = 0; i < 4; i++) a[i] = i;               /* counted loop: still in range */
  g += (int) offsetof (T, v);
  return g;
}
