#include <stdio.h>
class Point { int X; static Point Origin; };
int main() { printf("%d\n", Point.Origin.X); return 0; }
