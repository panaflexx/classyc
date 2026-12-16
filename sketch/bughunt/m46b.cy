#include <stdio.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
class Foo { int X; };
T Max<T>(T a, T b) { return a > b ? a : b; }
T Zero<T>() { T z = (T) 0; return z; }
T Id<T>(T a) { return a; }
T Twice<T>(T a) { return Max<T>(a, a) + Id<T>(a); }
int Len<T>(List<T> *l) { return l->Count(); }
V Conv<U, V>(U u) { return (V) u; }
int main() {
    check(Max<long>(3, 9000000000) == 9000000000, "long");
    check(Zero<int>() + 1 == 1, "postfix arithmetic after call");
    Foo f; f.X = 7;
    check(Id<Foo>(f).X == 7, "class type arg, member access");
    check(Id<Foo *>(&f)->X == 7, "pointer type arg");
    check(Id<String>("s") == "s", "String type arg");
    check(Twice<int>(4) == 8 && Twice<double>(1.5) == 3.0, "explicit args inside a generic body");
    auto l = new List<int>(); l->Add(1);
    check(Len<int>(l) == 1, "List<T>* parameter");
    List<int> *same = Id<List<int>*>(l);
    check(same == l, "nested generic type arg");
    check(Conv<double, int>(2.9) == 2, "two type arguments");
    int Max2 = 5, x = 3;
    check((x < Max2) == 1, "plain comparison still parses");
    delete l;
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
