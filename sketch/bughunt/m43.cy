#include <stdio.h>
int main() {
    String u = "Schöne Grüße";
    printf("%d %d %d\n", u.EndsWith("ße"), u.StartsWith("Sch"), u.Contains("ö"));
    String a = u.Upper(); String b = a.Lower();
    printf("[%s] [%s] [%s]\n", a, b, u.Upper().Lower());
    return 0;
}
