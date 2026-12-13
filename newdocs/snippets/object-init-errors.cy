/* What object initializers reject (this file doesn't compile). */
// EXIT: 1
#include <stdio.h>

class Temp {
    int X;
    String Site { get; }
    Temp() { X = 0; Site = "roof"; }
};

int main() {
    auto a = Temp { X = 1 };           /* the leading '.' is required */
    auto b = Temp { .Site = "yard" };  /* Site is get-only */
    printf("%d %d\n", a.X, b.X);
    return 0;
}
