/* Test 141: Self-assignment and swap through a temp */
#include <stdio.h>
class P { String Name; String Other; };
int main() {
    P a; a.Name = f"{1}a"; a.Other = "o";
    a = a;
    P b; b.Name = "bee";
    P t = move a; a = move b; b = move t;
    a = a;
    printf("%s %s %s\n", a.Name, b.Name, b.Other);
    return 0;
}
