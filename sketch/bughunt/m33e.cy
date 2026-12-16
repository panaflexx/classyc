#include <stdio.h>
class Box<T> { static int Made; T V; Box(T v) { V = v; Made++; } };
int main() { Box<int> a = Box<int>(1); printf("%d\n", a.Made); int m = Box<int>.Made; printf("%d\n", m); return 0; }
