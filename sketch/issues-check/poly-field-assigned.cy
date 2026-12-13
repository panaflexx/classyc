/* EXPECT run
 * Same field, but the constructor assigns it. Virtual call should work.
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
    Holder() { O = OnlyArg(4); }
};

int via(OnlyArg *p) { return p.V(); }

int main() {
    Holder h = Holder();
    int v = via(&h.O);
    printf("v=%d\n", v);
    return v == 4 ? 0 : 1;
}
