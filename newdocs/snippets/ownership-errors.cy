/* What the ownership analyzer rejects, and a mistake it lets through
   (this file doesn't compile: the double free and the view delete are
   reported). */
// EXIT: 1
#include <stdlib.h>
class Box { int V; };
int main() {
    Box *a = new Box();
    Box *alias = a;
    delete a;
    int v = alias.V;              /* use after free through an alias: NOT reported */
    char *p = malloc(4);
    free(p);
    free(p);                      /* double free */
    owned auto x = new Box();
    auto view = readonly x;
    delete view;                  /* deleting a borrowed view */
    return v;
}
