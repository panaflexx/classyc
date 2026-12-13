/* Static fields, and the value of a property assignment or ++ (05-classes). */
#include <stdio.h>

class Counter {
    static int Made = 0;
    static Counter *Last;
    int Id;
    Counter() { Id = ++Made; Last = this; }
    static int Total() { return Made; }
};

class Box<T> {
    static int Made;
    T V;
    Box(T v) { V = v; Made++; }
};

class Tally {
    int Count { get; set; }
    int Total { get; set; }
};

int main() {
    Counter a, b, c;
    printf("made %d, total %d, via object %d, last id %d\n",
           Counter.Made, Counter.Total(), a.Made, Counter.Last->Id);
    Box<int> x = Box<int>(1), y = Box<int>(2);
    Box<double> z = Box<double>(0.5);
    printf("Box<int> %d, Box<double> %d\n", Box<int>.Made, Box<double>.Made);

    Tally t;
    t.Count = 7;
    int old = t.Count++;
    int x2 = (t.Total += 5) * 2;
    printf("old %d, now %d, x %d\n", old, t.Count, x2);
    return 0;
}
