#include <stdio.h>
class Counter { static int Made; int Id; };
int main() { Counter.Made = 3; printf("Made=%d\n", Counter.Made); return 0; }
