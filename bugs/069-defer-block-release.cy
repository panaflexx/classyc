/* 069: `defer { free (p); }` on an `owned` binding.  The analyzer only
 * recognized `defer free (p);`, so it also synthesized its own scope-exit
 * release and p was freed twice. */
#include <stdio.h>
#include <stdlib.h>

int use (int n) {
    owned char *p = malloc (8);
    defer { free (p); }
    p[0] = (char) n;
    return p[0];
}

int main () {
    int s = 0;
    for (int i = 0; i < 100; i++) s += use (i);
    printf ("ok %d\n", s);
    return 0;
}
