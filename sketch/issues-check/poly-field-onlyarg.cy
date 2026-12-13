/* EXPECT compile-fail
 * By-value field of a polymorphic class that has only a parameterized
 * constructor. The field requires a constructor call.
 */
#include <stdio.h>

class OnlyArg {
    int X;
    OnlyArg(int x) { X = x; }
    virtual int V() { return X; }
};

class More : OnlyArg {
    More(int x) : base(x) { }
    override int V() { return X + 1; }
};

class Holder {
    OnlyArg O;
    Holder() { }
};

int via(OnlyArg *p) { return p.V(); }

int main() {
    printf("constructing\n");
    Holder h = Holder();
    printf("constructed\n");
    printf("v=%d\n", via(&h.O));
    return 0;
}
