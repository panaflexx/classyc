#include <stdio.h>
int main() {
    String s = "a";
    s += "b";
    String t = "c";
    t += s;
    printf("%s %s\n", s, t);
    return 0;
}
