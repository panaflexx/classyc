#include <stdio.h>
class Box {
    int N;
    Box() { N = 1; }
};
static void later(Box *b);
static void first(Box *b) { later(b); }
static void later(Box *b) { printf("later %d\n", b.N); }
int main() {
    Box *b = new Box();
    first(b);
    delete b;
    return 0;
}
