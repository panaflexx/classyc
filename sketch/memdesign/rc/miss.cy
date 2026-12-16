#include <stdio.h>
class Box { int V; Box (int v) { V = v; } };
class Q { int N; Q () { N = 0; } Q *Add (int k) { N += k; return this; } int Total () { return N; } };
void show (Box *b) { printf ("%d\n", b.V); }
void take (owned Box *b) { delete b; }
void a1 () { Box *b = new Box (5); take (move b); delete b; }
void a2 () { show (new Box (8)); }
int a3 () { return new Q ().Add (1).Add (2).Total (); }
int a4 () { int t = new Q ().Add (1).Total (); return t; }
int main () { return 0; }
