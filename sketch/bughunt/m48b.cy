#include <stdio.h>
int main() {
    dict u = json("{\"lone\": \"a\\ud800b\"}");
    const char *l = (char *) u.lone;
    for (int i = 0; l[i]; i++) printf("%02x ", (unsigned char) l[i]);
    const char *e = "a\xef\xbf\xbd" "b";
    printf("| ");
    for (int i = 0; e[i]; i++) printf("%02x ", (unsigned char) e[i]);
    printf("\n");
    return 0;
}
