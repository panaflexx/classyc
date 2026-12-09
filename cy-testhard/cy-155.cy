/* Test 155: Syntax README-OOP's tour shows that isn't implemented:
   `is C v`, `x is Interface`, `?:` over bound methods and class values
   (expected to fail cleanly until they are) */
#include <stdio.h>
interface Named { int Size(); }
class Animal { virtual int K() { return 0; } };
class Dog : Animal impl Named { int Size() { return 4; } int N; override int K() { return 1; } int Get() { return N; } };
class Pt { int X; };
int main(int argc, char **argv) {
    Animal *a = new Dog();
    if (a is Dog d) printf("%d\n", d.N);
    if (a is Named) printf("named\n");
    Dog *g = new Dog();
    Func<int()> f = argc > 1 ? g.Get : g.K;
    Pt p, q; p.X = 1; q.X = 2;
    Pt r = argc > 1 ? p : q;
    printf("%d %d\n", f(), r.X);
    return 0;
}
