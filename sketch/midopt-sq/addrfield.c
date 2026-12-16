#include <stdio.h>
#include <stddef.h>
#include <string.h>
typedef struct { int nErr; int nested; int nVar; int x, y; } P;
#define SAVE_SZ (sizeof (P) - offsetof (P, nVar))
void run (P *pParse) {
  char saveBuf[SAVE_SZ];
  if (pParse->nErr) return;
  pParse->nested++;
  memcpy (saveBuf, &pParse->nVar, SAVE_SZ);
  memset (&pParse->nVar, 0, SAVE_SZ);
  memcpy (&pParse->nVar, saveBuf, SAVE_SZ);
  pParse->nested--;
}
int main (void) { P p = {0, 0, 1, 2, 3}; run (&p); printf ("%d\n", p.y); return 0; }
