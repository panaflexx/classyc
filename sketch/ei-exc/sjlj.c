#include <stdio.h>
#include <setjmp.h>
static jmp_buf a, b, c;
static void jump (jmp_buf *j, int v) { longjmp (*j, v); }
int main (void) {
  int trail = 0, n = 0;
  /* two buffers, one function: return to the outer one */
  if (setjmp (a) == 0) {
    if (setjmp (b) == 0) jump (&a, 7);
    else trail += 100;                /* wrong: came back to b */
  } else trail += 1;
  /* three levels, unwinding one at a time */
  volatile int depth = 0;
  if (setjmp (a) == 0) {
    if (setjmp (b) == 0) {
      if (setjmp (c) == 0) jump (&c, 1);
      else { depth = 3; jump (&b, 1); }
    } else { depth = depth * 10 + 2; jump (&a, 1); }
  } else depth = depth * 10 + 1;
  /* the same setjmp site again and again in a loop */
  for (int i = 0; i < 1000; i++)
    if (setjmp (a) == 0) jump (&a, 1); else n++;
  int ok = trail == 1 && depth == 321 && n == 1000;
  printf ("%s trail=%d depth=%d n=%d\n", ok ? "ok" : "BAD", trail, (int) depth, n);
  return !ok;
}
