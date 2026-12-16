#include <stdio.h>
class Counter { static int Made; int Id; Counter() { Id = ++Made; } static int Total() { int m = Made; return m; } };
int main() { Counter a, b; printf("Made=%d Id=%d\n", Counter.Made, b.Id); return 0; }
