/* Test 170: Virtual/override/property misuse in many forms (errors expected) */
#include <stdio.h>
interface I { int P { get; } void M(); }
class Base { virtual int F(int x) { return x; } virtual int G() { return 0; } int H() { return 1; } };
class D1 : Base { override int F(double x) { return 0; } };
class D2 : Base { override int H() { return 2; } };
class D3 : Base { virtual int G() { return 3; } };
class D4 : Base { override int Missing() { return 4; } };
class D5 : Base { virtual int F(int x) { return x; } virtual int F(int x, int y) { return y; } };
class Pr { int X { get; set; } int X; };
int main() { return 0; }
