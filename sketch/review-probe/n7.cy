#include <stdio.h>
String? f(String s) { return s; }
int main() { String? s4 = f("x"); printf("%d\n", s4.HasValue); return 0; }
