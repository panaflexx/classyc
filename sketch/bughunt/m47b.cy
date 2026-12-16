#include <stdio.h>
class Fl { double F; };
int main() {
    Fl fl; fl.F = 0.0 / 0.0;
    printf("start\n");
    String nj = json(fl);
    printf("nan -> %s\n", nj);
    dict pd = json(nj);
    printf("reparsed\n");
    return 0;
}
