/* c-goto-and-calls.c — ownership in plain C: goto, calls the checker can't
 * see into, free helpers, floating division.  (From oggenc and sqlite3 in
 * TEST/.)  Lines marked WARN must draw a diagnostic; no other line may.
 */
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

int g (void);
void h (char *);                /* declared, body not visible */

/* goto reaches its label: the free there is on the goto path */
int goto_error_path (void) {
  char *p = malloc (4);
  if (g ()) goto err;
  free (p);
  return 0;
err:
  free (p);
  return 1;
}

/* ...so a double free after the label is caught */
int goto_double_free (void) {
  char *p = malloc (4);
  if (g ()) goto err;
  free (p);
  return 0;
err:
  free (p);
  free (p);                     /* WARN */
  return 1;
}

/* a backward goto is a loop */
int goto_loop (void) {
  char *p = malloc (4);
again:
  if (g ()) goto again;
  free (p);
  return 0;
}

/* passing a malloc'd pointer to an unknown C function and freeing it after */
int lent_then_freed (void) {
  char *s = malloc (8);
  int k = atoi (s);
  h (s);
  free (s);
  return k;
}

/* the same in a loop with early returns (oggenc's create_directories) */
int lent_in_loop (const char *fn) {
  char *segment = malloc (strlen (fn) + 1);
  struct stat sb;
  while (g ()) {
    if (stat (segment, &sb)) {
      free (segment);
      return -1;
    }
    if (mkdir (segment, 0777)) {
      free (segment);
      return -1;
    }
  }
  free (segment);
  return 0;
}

/* lending doesn't hide a real double free */
int lent_double_free (void) {
  char *s = malloc (8);
  h (s);
  free (s);
  free (s);                     /* WARN */
  return 0;
}

/* a free helper that frees a cast copy of its parameter (libvorbis) */
typedef void info_t;
typedef struct { int a; } T;
static void free_info (info_t *i) {
  T *info = (T *) i;
  if (info) {
    memset (info, 0, sizeof (*info));
    free (info);
  }
}
T *unpack (void) {
  T *info = calloc (1, sizeof (*info));
  if (g ()) goto err_out;
  return info;
err_out:
  free_info (info);
  return NULL;
}

/* real leak on an error return still reported */
T *unpack_leaky (void) {
  T *info = calloc (1, sizeof (*info));      /* WARN */
  if (g ()) return NULL;
  return info;
}

/* floating division by an integer constant is not a division by zero */
double fdiv (double d) {
  d *= (1. / (15 + 1));
  return d + 3.0 / 2;
}
int idiv (int a) {
  int z = 0;
  return a / z;                 /* WARN */
}
