#include <stdio.h>
#include <string.h>
class Tag { String Name; };
String g;
String ret(char *p) { return p; }
int main() {
    char buf[8]; strcpy(buf, "abc");
    String s; s = buf;
    Tag t; t.Name = buf;
    g = buf;
    String r = ret(buf);
    buf[0] = 'X';
    printf("%s %s %s %s\n", (char *) s, (char *) t.Name, (char *) g, (char *) r);
    String lit; lit = "lit"; t.Name = "x"; g = "y";
    printf("%s %s %s\n", (char *) lit, (char *) t.Name, (char *) g);
    return 0;
}
