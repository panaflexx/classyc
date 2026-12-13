/* Automatic ToString() in f-strings and String + obj (03-strings). */
#include <stdio.h>

class Point {
    int X, Y;
    Point(int x, int y) { X = x; Y = y; }
    String ToString() { return f"({X}, {Y})"; }
};

class Shape { virtual String ToString() { return "shape"; } virtual ~Shape() { } };
class Square : Shape { override String ToString() { return "square"; } };

int main() {
    Point p = Point(3, 4);
    Point *np = null;
    printf("%s\n", f"p={p}, np={np}, pad=[{p:-8s}]");
    String s = "at " + p;
    printf("%s\n", s);
    Shape *sh = new Square();
    printf("%s\n", f"{sh}");                 /* virtual dispatch */
    delete sh;
    return 0;
}
