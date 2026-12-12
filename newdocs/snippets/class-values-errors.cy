/* What the compiler rejects about class values (this file doesn't compile). */
// EXIT: 1
#include "list.h"

class Handle { int Fd; ~Handle() { } };
class Shape { virtual double Area() { return 0; } };
class Circle : Shape { double R; override double Area() { return R * R * 3.14; } };

int main() {
    Handle a;
    Handle b = a;                   /* move-only: needs `move a` */
    Handle c = move a;               /* fine */
    auto xs = List<int>();
    auto ys = xs;                   /* collections are move-only too */
    Circle ci;
    Shape s = ci;                   /* slicing a polymorphic class */
    return 0;
}
