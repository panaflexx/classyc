/* c-null-and-maybe-free.c — null checks, `p = NULL` after free, and a use
 * after a free on some paths.  Lines marked WARN must draw a diagnostic;
 * no other line may.
 */
#include <stdlib.h>

int g (void);
void h (char *);

/* the usual C: check, use, free */
int checked_use (void) {
  char *s = malloc (8);
  if (s) s[0] = 1;
  free (s);
  return 0;
}
int early_return (void) {
  char *s = malloc (8);
  if (!s) return 1;
  s[0] = 1;
  free (s);
  return 0;
}
int checked_free (void) {
  char *s = malloc (8);
  if (s != NULL) free (s);
  return 0;
}

/* free, then null: a later check or free is fine */
int free_then_null (void) {
  char *s = malloc (8);
  if (g ()) {
    free (s);
    s = NULL;
  }
  if (s && g ()) s[0] = 1;
  free (s);
  return 0;
}

/* freed on some paths, then used */
int maybe_freed_use (void) {
  char *s = malloc (8);
  if (g ()) free (s);
  h (s);                        /* WARN */
  return 0;
}
int maybe_freed_read (void) {
  char *s = malloc (8);
  if (g ()) free (s);
  s[0] = 1;                     /* WARN */
  return 0;
}
/* ...a null test of it is fine; freeing it again is a risk */
int maybe_freed_free (void) {
  char *s = malloc (8);
  if (g ()) free (s);
  if (s) g ();
  free (s);                     /* WARN */
  return 0;
}

/* freed on both paths: nothing to warn about */
int freed_both (void) {
  char *s = malloc (8);
  if (g ()) free (s);
  else free (s);
  return 0;
}

/* definite errors stay errors */
int double_free (void) {
  char *s = malloc (8);
  if (s) free (s);
  free (s);                     /* WARN */
  return 0;
}
