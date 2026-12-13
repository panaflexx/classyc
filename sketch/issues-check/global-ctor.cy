/* EXPECT run
 * Global and static class values: type header vs constructor side effect.
 */
#include <stdio.h>

int hits = 0;

class Base {
    int X;
    Base() { hits++; X = 7; }
    virtual int Kind() { return X; }
};

class Leaf : Base {
    override int Kind() { return X + 1; }
};

Base g;
static Base file_static;

void inner() {
    static Base fn_static;
    printf("fn_static=%d hits=%d\n", fn_static.Kind(), hits);
}

int main() {
    printf("before hits=%d g=%d file_static=%d\n", hits, g.Kind(), file_static.Kind());
    Base local;
    printf("after_local hits=%d local=%d\n", hits, local.Kind());
    inner();
    inner();
    return 0;
}
