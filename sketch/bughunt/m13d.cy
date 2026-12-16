#include <stdio.h>
class Inner { int A; String S; };
class Esc { String S; };
int main() {
    Esc e;
    Inner bad = (Inner) json("{\"A\": 1}");
    return 0;
}
