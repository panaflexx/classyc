#include <stdio.h>
#include <string.h>
enum Color { red, green, blue };
class Ship { int X; };
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
Color pick(int i) { return i == 0 ? red : i == 1 ? green : blue; }
int main() {
    Color c = blue;
    check(c.nameof() == "blue", "enum value nameof == literal");
    check(pick(1).nameof() == "green", "runtime enum value");
    Ship s;
    check(nameof<Color>() == "Color" && typeof<Ship *>() == "Ship*", "nameof<T> / typeof<T>");
    check(nameof(s) == "s", "nameof(identifier)");
    String n = c.nameof();
    n += "!";
    check(n == "blue!" && n.Length() == 5, "String methods on the result");
    check(green.nameof() < red.nameof(), "ordering");
    printf("%s %s %s\n", c.nameof(), nameof<Ship>(), f"{pick(0).nameof()}");
    check(strlen(c.nameof()) == 4, "still usable as a char *");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
