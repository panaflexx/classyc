#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <errno.h>
#include <sys/stat.h>
int mk (const char *fn) {
  char *segment = malloc (strlen (fn) + 1);
  const char *start = fn, *end;
  struct stat statbuf;
  while ((end = strpbrk (start + 1, "/")) != NULL) {
    memcpy (segment, fn, end - fn);
    segment[end - fn] = 0;
    if (stat (segment, &statbuf)) {
      if (errno == ENOENT) {
        if (mkdir (segment, 0777)) { free (segment); return -1; }
      } else { free (segment); return -1; }
    }
    else if (!S_ISDIR (statbuf.st_mode)) { return -1; }
    start = end + 1;
  }
  free (segment);
  return 0;
}
int main (void) { return mk ("/tmp/x"); }
