#include <stdio.h>
#define SQ(x) ((x) * (x))
#define LIMIT 10
int main() {
    int a = SQ(3);
    String s = f"{SQ(3)} {LIMIT} {a}";
    printf("%s\n", s);
    return 0;
}
