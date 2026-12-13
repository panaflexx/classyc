/* A generic class's methods are checked when something uses them. */
#include <stdio.h>

class Box<T> {
    T Val;
    Box(T v) { Val = v; }
    T Get() { return Val; }
    int Len() { return Val.Length(); }   /* only makes sense for String */
};

int main() {
    Box<String> s = Box<String>("hello");
    Box<int> n = Box<int>(7);            /* fine: Box<int>.Len is never used */
    printf("%s %d %d\n", s.Get(), s.Len(), n.Get());
    return 0;
}
