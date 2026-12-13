/* EXPECT run
 * Control: a polymorphic field whose class has a default constructor.
 */
#include <stdio.h>

class Base {
    int X;
    virtual int Kind() { return 1; }
};

class Leaf : Base {
    override int Kind() { return 2; }
};

class Holder {
    Base B;
    Leaf L;
    Holder() { }
};

int via(Base *p) { return p.Kind(); }

int main() {
    Holder h = Holder();
    int b = via(&h.B);
    int l = via(&h.L);
    printf("b=%d l=%d\n", b, l);
    return b == 1 && l == 2 ? 0 : 1;
}
