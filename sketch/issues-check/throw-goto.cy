/* EXPECT run
 * A goto in the function skips throw-time cleanup of that function.
 */
#include <stdio.h>

int deaths = 0;
int defs = 0;

[[copyable_no_release]]
class G {
    int Id;
    G(int id) { Id = id; }
    ~G() { deaths++; printf("dtor %d\n", Id); }
};

void boom() { throw new RuntimeException("boom"); }

void with_goto(int go) {
    G g = G(1);
    defer defs++;
    if (go) goto skip;
    boom();
skip:;
}

void no_goto() {
    G g = G(2);
    defer defs++;
    boom();
}

int main() {
    try { with_goto(0); } catch (Exception e) {
        printf("goto deaths=%d defs=%d\n", deaths, defs);
    }
    deaths = 0;
    defs = 0;
    try { no_goto(); } catch (Exception e) {
        printf("plain deaths=%d defs=%d\n", deaths, defs);
    }
    return 0;
}
