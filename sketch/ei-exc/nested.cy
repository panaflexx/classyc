#include <stdio.h>
int main() {
    int outer = 0;
    try {
        try { throw new RuntimeException("inner"); }
        catch (NullException e) { printf("wrong\n"); }
    } catch (Exception e) { outer = 1; }
    printf("outer=%d\n", outer);
    return outer ? 0 : 1;
}
