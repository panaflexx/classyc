#include <stdio.h>
class Point { int X, Y; Point(int x, int y) { X = x; Y = y; } String ToString() { return f"({X}, {Y})"; } };
int main() {
int? empty; int? z = 0; int? x = 42;
if (x.HasValue) printf("%d\n", x.Value);
int a = empty.GetValueOrDefault(-1); int b = empty ?? 99; int? c = empty ?? x ?? 0;
bool eq = (x == 42 && empty == null); int raw = (int) x;
Point? pt = Point(3, 4); int px = pt?.X ?? -1;
String s = f"{empty}, {x}, {pt}";
printf("%d %d %d %d %d %d %s z=%d\n", a, b, c.Value, eq, raw, px, s, z.HasValue);
Point p = Point(3, 4); Point *np = null;
String s2 = f"p={p}, np={np}, pad={p:-8s}|";
printf("%s\n", s2);
return 0; }
