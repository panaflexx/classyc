/* EXPECT run
 * File-scope and function-local static class values run the same default
 * constructor a local `Tick t;` does. A class with only a parameterized
 * constructor is not called (its type header still makes the virtual call
 * safe). Exit 0 when the counts match.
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

class Plain {
    int N;
    Plain() { hits++; N = 3; }
    int Get() { return N; }
};

class NeedArg {
    int V;
    NeedArg(int v) { V = v; }
    virtual int Get() { return V; }
};

Base g;
static Base file_static;
Plain plain;
NeedArg na;
extern Base trailing;

void inner() {
    static Base fn_static;
    static Plain fn_plain;
    printf("fn_static=%d fn_plain=%d hits=%d\n", fn_static.Kind(), fn_plain.Get(), hits);
}

int main() {
    int ok = 1;
    printf("before hits=%d g=%d file_static=%d plain=%d na=%d trailing=%d\n",
           hits, g.Kind(), file_static.Kind(), plain.Get(), na.Get(), trailing.Kind());
    /* g, file_static, plain, trailing.  na has no default constructor. */
    if (hits != 4 || g.Kind() != 7 || file_static.Kind() != 7 || plain.Get() != 3
        || na.Get() != 0 || trailing.Kind() != 7)
        ok = 0;
    Base local;
    printf("after_local hits=%d local=%d\n", hits, local.Kind());
    if (hits != 5 || local.Kind() != 7) ok = 0;
    inner();
    if (hits != 7) ok = 0;
    inner();
    if (hits != 7) ok = 0;
    printf("ok=%d\n", ok);
    return ok ? 0 : 1;
}

Base trailing;
