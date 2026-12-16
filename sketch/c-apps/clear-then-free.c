#include <stdlib.h>
#include <string.h>
typedef struct { char *body; long *vals; } S;
extern int s_clear (S *os);
int s_clear (S *os) {
  if (os) {
    if (os->body) free (os->body);
    if (os->vals) free (os->vals);
    memset (os, 0, sizeof (*os));
  }
  return 0;
}
int s_destroy (S *os) {
  if (os) {
    s_clear (os);
    free (os);
  }
  return 0;
}
int main (void) {
  S *s = calloc (1, sizeof (S));
  s->body = malloc (8);
  s_destroy (s);
  return 0;
}
