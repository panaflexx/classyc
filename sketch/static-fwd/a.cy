#include <stdio.h>
static void later(int x);
static void first(int x) { later(x + 1); }
static void later(int x) { printf("later %d\n", x); }
int main() { first(1); return 0; }
