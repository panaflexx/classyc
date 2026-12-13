#include <stdio.h>
class E { int H; int Port; E(int h = 1, int port = 2) { H = h; Port = port; } };
int main() { int port = 5; E *e2 = new E(port = 7); printf("H=%d Port=%d local=%d\n", e2->H, e2->Port, port); delete e2; return 0; }
