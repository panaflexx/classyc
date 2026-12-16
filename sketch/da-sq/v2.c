typedef struct { int p1, p2; } Op;
int a (Op *aOp, int nOp) {      /* loop + nested loop, no switch */
  Op *pOp; int acc = 0;
  for (int pc = 0; pc < nOp; pc++) {
    pOp = &aOp[pc];
    for (int i = 0; i < pOp->p2; i++) acc += pOp->p1;
  }
  return acc;
}
int b (Op *aOp, int nOp) {      /* switch inside a loop, no nested loop */
  Op *pOp; int acc = 0;
  for (int pc = 0; pc < nOp; pc++) {
    pOp = &aOp[pc];
    switch (pOp->p1) { case 1: acc += pOp->p2; break; }
  }
  return acc;
}
int c (Op *aOp) {               /* nested loop, no outer loop */
  Op *pOp; int acc = 0;
  pOp = &aOp[0];
  for (int i = 0; i < pOp->p2; i++) acc += pOp->p1;
  return acc;
}
int main (void) { return 0; }
