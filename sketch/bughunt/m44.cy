#include <stdio.h>
#include "list.h"
int main() { String s = "a,b"; String x = (String) s.Split(","); printf("[%s]\n", x); return 0; }
