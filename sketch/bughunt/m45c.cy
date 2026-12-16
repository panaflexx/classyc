#include <stdio.h>
class K { int X; void Fix() { X = 5; } int Get() const { if (X == 0) ((K *) this)->Fix(); return X; } int Get2() const { if (X == 0) this->Fix(); return X; } };
int main() { K k; k.X = 0; printf("%d\n", k.Get()); k.X = 0; printf("%d\n", k.Get2()); return 0; }
