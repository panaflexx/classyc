/* f-string format specs: {expr:spec}, a basic printf spec. */
#include <stdio.h>

int main() {
    int n = 7; long big = 12345678901; unsigned mask = 255;
    double pi = 3.14159; String name = "Ada";
    printf("%s\n", f"[{n:04d}] [{n:-4d}] [{n:+d}] [{big:d}]");
    printf("%s\n", f"[{mask:x}] [{mask:#X}] [{mask:08o}]");
    printf("%s\n", f"[{pi:.2f}] [{pi:9.3f}] [{pi:e}] [{n:.1f}]");
    printf("%s\n", f"[{name:6s}] [{name:-6s}] [{'Q':c}]");
    printf("%s\n", f"[{n > 5 ? pi : 0.0:.1f}] [{{n:04d}}] [{n}]");   /* ?: colon, literal braces */
    return 0;
}
