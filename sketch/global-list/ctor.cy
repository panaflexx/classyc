#include <stdio.h>
class Counter { int N; Counter() { N = 41; } };
static Counter c;
int bump() { c.N++; return c.N; }
