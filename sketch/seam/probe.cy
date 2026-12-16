#include <stdio.h>
#include <string.h>
#include "list.h"
class Shape { String Name; Shape(String n) { Name = n; } virtual ~Shape() { } };
int main() {
    String a = "abc";
    String b = (String)"ab" + "c";
    printf("eq=%d ne=%d\n", a == b, a != b);
    printf("s=%s\n", a);
    List<Shape*> *l = new List<Shape*>();
    l.Add(new Shape("x"));
    for (Shape *s in l) printf("%s\n", s.Name);
    return 0;
}
