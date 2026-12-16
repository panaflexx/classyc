#include <stdio.h>
#include "list.h"
int main() { String c = "w1-2-3"; printf("%d %d\n", c.StartsWith("w"), (int) c.Split("-").Count()); return 0; }
