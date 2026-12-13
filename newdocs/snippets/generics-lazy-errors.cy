/* ...and then an error inside the method is reported (this file doesn't compile). */
// EXIT: 1
#include <stdio.h>

class Box<T> {
    T Val;
    Box(T v) { Val = v; }
    int Len() { return Val.Length(); }
};

int main() {
    Box<int> n = Box<int>(7);
    printf("%d\n", n.Len());             /* Box<int>.Len is used: int has no Length */
    return 0;
}
