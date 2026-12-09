/* Test 171: Generic class instantiated deep and recursively */
#include <stdio.h>
class Box<T> { T Val; T Get() { return Val; } };
class Wrap<T> { Box<T> Inner; String Tag; };
int main() {
    Box<Box<Box<Box<Box<int>>>>> deep;
    deep.Val.Val.Val.Val.Val = 42;
    Wrap<Wrap<Wrap<String>>> w;
    w.Inner.Val.Inner.Val.Inner.Val = "core";
    w.Tag = "outer";
    Wrap<Wrap<Wrap<String>>> w2 = w;
    w2.Inner.Val.Inner.Val.Inner.Val = "changed";
    printf("%d %s %s %s\n", deep.Get().Get().Get().Get().Get(), w.Inner.Val.Inner.Val.Inner.Val,
           w2.Inner.Val.Inner.Val.Inner.Val, w2.Tag);
    return 0;
}
