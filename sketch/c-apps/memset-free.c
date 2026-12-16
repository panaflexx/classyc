#include <stdlib.h>
#include <string.h>
typedef struct { int a, b; } T;
void wipe_and_free (T *p) {
  if (p) {
    memset (p, 0, sizeof (*p));
    free (p);
  }
}
int main (void) { wipe_and_free (calloc (1, sizeof (T))); return 0; }
