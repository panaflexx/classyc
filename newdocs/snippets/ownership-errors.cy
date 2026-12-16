/* What the ownership analyzer rejects, and a mistake it lets through
   (this file doesn't compile: the alias read, the double free and the view
   delete are reported). */
// EXIT: 1
#include <stdlib.h>
class Box { int V; };
int main() {
    Box *a = new Box();
    Box *alias = a;
    Box *slots[1];
    slots[0] = a;                 /* a copy in an array slot: not tracked */
    delete a;
    int v = alias.V;              /* use after free through an alias: reported */
    v += slots[0].V;              /* the same through the array slot: NOT reported */
    char *p = malloc(4);
    free(p);
    free(p);                      /* double free */
    owned auto x = new Box();
    auto view = readonly x;
    delete view;                  /* deleting a borrowed view */
    return v;
}
