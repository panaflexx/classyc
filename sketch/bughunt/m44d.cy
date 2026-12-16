#include "list.h"
class P { int X; };
int main() { P p; auto l = List<int>(); int *ip = 0; String a = (String) &p; String b = (String) &l; String c = (String) ip; String d = (String) p; return 0; }
