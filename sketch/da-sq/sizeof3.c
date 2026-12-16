#include <stdio.h>
#include <stdlib.h>
typedef struct { int nField; char *aColl[1]; } K;
int f (int n, void *zP4) {
  if (n == 1) {
    return 0;
  } else if (n == 2) {
    K *pKeyInfo;
    int nField, nByte;
    nField = ((K *) zP4)->nField;
    nByte = sizeof (*pKeyInfo) + (nField - 1) * sizeof (pKeyInfo->aColl[0]) + nField;
    pKeyInfo = malloc (nByte);
    pKeyInfo->nField = nField;
    n = pKeyInfo->nField;
    free (pKeyInfo);
  }
  return n;
}
int main (void) { K k = {3}; printf ("%d\n", f (2, &k)); return 0; }
