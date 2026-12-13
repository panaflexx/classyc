/* EXPECT run
 * A stack value the compiler may move out is destroyed on throw when
 * it was not moved. After `x = move v`, the throw destroys x and not v.
 */
#include <stdio.h>

[[copyable_no_release]]
class G {
    int Id;
    G(int id) { Id = id; }
    ~G() { printf("dtor %d\n", Id); }
};

void boom() { throw new RuntimeException("boom"); }

void maybe_move(int take) {
    G v = G(1);
    G x = G(2);
    if (take) x = move v;
    boom();
}

void no_move() {
    G v = G(3);
    G x = G(4);
    boom();
}

int main() {
    printf("maybe\n");
    try { maybe_move(0); } catch (Exception e) { printf("caught maybe\n"); }
    printf("moved\n");
    try { maybe_move(1); } catch (Exception e) { printf("caught moved\n"); }
    printf("plain\n");
    try { no_move(); } catch (Exception e) { printf("caught plain\n"); }
    return 0;
}
