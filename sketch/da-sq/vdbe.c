#include <stdio.h>
typedef struct { int opcode, p1, p2; } Op;
int run (Op *aOp, int nOp) {
  Op *pOp;
  int pc, acc = 0;
  for (pc = 0; pc < nOp; pc++) {
    pOp = &aOp[pc];
    switch (pOp->opcode) {
    case 1: {
      int i;
      for (i = 0; i < pOp->p2; i++) acc += pOp->p1;
      break;
    }
    case 2:
      acc -= pOp->p1;
      break;
    }
  }
  return acc;
}
int main (void) { Op ops[2] = {{1, 2, 3}, {2, 1, 0}}; printf ("%d\n", run (ops, 2)); return 0; }
