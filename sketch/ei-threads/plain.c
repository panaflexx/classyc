#include <stdio.h>
#include <pthread.h>
static long work (long n) { long s = 0; for (long i = 0; i < n; i++) s += i % 7; return s; }
static void *run (void *a) { long r = 0; for (int k = 0; k < 200; k++) r += work (10000); *(long *) a = r; return NULL; }
int main (void) {
  pthread_t t[4]; long r[4];
  for (int i = 0; i < 4; i++) pthread_create (&t[i], NULL, run, &r[i]);
  for (int i = 0; i < 4; i++) pthread_join (t[i], NULL);
  int ok = 1; for (int i = 0; i < 4; i++) ok &= r[i] == r[0];
  printf ("%s %ld\n", ok ? "ok" : "MISMATCH", r[0]); return !ok;
}
