/* Test 182: Methods returning this-based class values and chaining */
#include <stdio.h>
class Vec { double X; double Y;
    Vec Add(Vec o) { Vec r; r.X = X + o.X; r.Y = Y + o.Y; return r; }
    Vec Scale(double k) { Vec r; r.X = X * k; r.Y = Y * k; return r; }
    Vec Self() { return *this; }
};
class Named { String N; Vec V; Named With(String n) { Named c = *this; c.N = n; return c; } };
int main() {
    Vec a; a.X = 1; a.Y = 2;
    Vec b = a.Add(a).Scale(3).Add(a.Self()).Self();
    Named n; n.N = "orig"; n.V = b;
    Named m = n.With("copy").With("copy2");
    printf("%.0f %.0f %s %s %.0f\n", b.X, b.Y, n.N, m.N, m.V.Y);
    return 0;
}
