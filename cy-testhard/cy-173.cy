/* Test 173: Constructors throwing, partial construction, delete in catch */
#include <stdio.h>
int made = 0, gone = 0;
class Part { String N; Part(String n) { N = n; made++; } ~Part() { gone++; } };
class Whole {
    Part *A; Part *B;
    Whole(int fail) {
        A = new Part("a");
        if (fail) throw new ValueException("ctor failed");
        B = new Part("b");
    }
    ~Whole() { delete A; delete B; }
};
int main() {
    for (int i = 0; i < 10; i++) {
        try {
            Whole *w = new Whole(i % 2);
            delete w;
        } catch (ValueException e) {
            printf("caught %d: %s\n", i, e.Message);
        }
    }
    printf("made=%d gone=%d\n", made, gone);
    return 0;
}
