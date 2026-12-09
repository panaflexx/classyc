/* Test 136: Move inside a loop with re-assignment each iteration */
#include <stdio.h>
class P { String Name; };
P mk(int i) { P p; p.Name = f"n{i}"; return p; }
int main() {
    P cur = mk(0);
    P last;
    for (int i = 1; i < 50; i++) {
        last = move cur;
        cur = mk(i);
    }
    printf("%s %s\n", last.Name, cur.Name);
    return 0;
}
