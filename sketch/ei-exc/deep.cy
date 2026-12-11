#include <stdio.h>
int caught = 0, rounds = 0;
void thrower(int i) { throw new RuntimeException("x"); }
void middle(int i) {
    try { thrower(i); }
    catch (NullException e) { caught += 1000; }   /* never matches: rethrows */
}
int main() {
    for (int i = 0; i < 500; i++) {
        try {
            try {
                try { middle(i); }
                catch (KeyException e) { caught += 1000; }
            } catch (ValueException e) { caught += 1000; }
        } catch (Exception e) { caught++; }
        rounds++;
    }
    printf("caught=%d rounds=%d\n", caught, rounds);
    return caught == 500 && rounds == 500 ? 0 : 1;
}
