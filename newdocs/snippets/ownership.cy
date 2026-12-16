/* The static ownership analyzer: owned, move, readonly, unowned, and its warnings. */
#include <stdio.h>
#include <stdlib.h>

class Box { int V; Box(int v) { V = v; } ~Box() { printf("  ~Box %d\n", V); } };

Box *make(int v) { return new Box(v); }        /* returning hands ownership to the caller */
void keep(Box *b) { }

void leaky() {
    Box *b = new Box(1);                         /* warning: never deleted */
    printf("  leaky uses %d\n", b.V);
}

int main() {
    printf("owned is released at scope exit:\n");
    {
        owned auto x = new Box(2);
        owned auto y = move x;                   /* x is now a read-only view */
        auto view = readonly y;                  /* a borrowed, read-only view */
        printf("  view %d\n", view.V);
    }
    printf("defer delete:\n");
    {
        Box *d = make(3);
        defer delete d;
    }
    printf("delete nulls the variable, so a second delete is a no-op:\n");
    unowned Box *u = new Box(4);                 /* unowned: the analyzer ignores this one */
    delete u;
    delete u;
    printf("  u is %s\n", u == 0 ? "null" : "set");
    leaky();
    char *raw = malloc(8);                       /* malloc'd memory is tracked too */
    free(raw);
    return 0;
}

/* MEM-ALIVE: leaky() shows the leak warning; its Box is never deleted. */
