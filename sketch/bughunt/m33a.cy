#include <stdio.h>
#include "list.h"
class Counter;
static Counter *__sf_Counter_Inst;
class Counter { int Id; static int X() { return __sf_Counter_Inst != null ? __sf_Counter_Inst->Id : -1; } };
int main() { Counter c; c.Id = 4; __sf_Counter_Inst = &c; printf("%d\n", Counter.X()); return 0; }
