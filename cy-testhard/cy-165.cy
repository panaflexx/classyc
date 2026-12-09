/* Test 165: Class that contains itself by value, directly and mutually (errors expected) */
#include <stdio.h>
class Node { int V; Node Next; };
class A { int X; B Bv; };
class B { String S; A Av; };
int main() {
    Node n;
    A a;
    A a2 = a;
    printf("%d\n", n.V);
    return 0;
}
