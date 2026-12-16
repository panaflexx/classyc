#include <stdio.h>
class Counter {
    static int Made = 5;
    int Id;
    Counter() { Id = ++Made; }
    int Get() { return Made; }
};
int main() { Counter a; printf("%d %d %d\n", Counter.Made, a.Get(), a.Id); return 0; }
