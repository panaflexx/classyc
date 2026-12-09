/* Test 174: Garbage tokens inside class bodies and generics (errors expected) */
#include <stdio.h>
class Weird {
    int A
    String B;;;
    void M() { return 1 }
    int N(int x) { return x +; }
    Func<int(> Broken;
    List<<int>> L;
    @ $ ;
};
class Gen<T, > { T X; };
class Gen2<> { int Y; };
int main() {
    Weird w;
    Gen<int> g;
    return 0;
}
