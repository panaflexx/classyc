#include <stdio.h>
class Animal {
    String Name;
    virtual String Describe() { return Name; }
    virtual ~Animal() { }
};
class Bird : Animal { };
int main() {
    Animal *a = new Bird();
    a.Name = "x";
    printf("%d\n", a.Describe() == "x");
    printf("%s\n", f"({a.Describe()})");
    delete a;
    return 0;
}
