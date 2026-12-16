#include <stdio.h>
class P { String Name; String Describe() { return "I am " + Name; } };
String g() { return "lit"; }
int main() {
    P p; p.Name = "bob";
    printf("%s|%s|%d\n", p.Describe(), p.Name, g() == "lit");
    String s = 0;
    printf("%d %d\n", s == 0, s == NULL);
    return 0;
}
