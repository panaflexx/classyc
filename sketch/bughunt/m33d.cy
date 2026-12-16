#include <stdio.h>
class Box<T> { T V; static int Hi() { return 7; } };
int main() { printf("%d\n", Box<int>.Hi()); return 0; }
