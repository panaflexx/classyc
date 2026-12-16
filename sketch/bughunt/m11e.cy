#include <stdio.h>
#include "map.h"
class Pt { int K; int V; String Show() { return f"{K}={V}"; } };
int main() { Pt p; p.K = 1; p.V = 2; printf("%s\n", p.Show()); return 0; }
