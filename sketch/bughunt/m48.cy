#include <stdio.h>
#include <string.h>
class R { long Big; };
int main() {
    R r; r.Big = 9007199254740993;
    String js = json(r);
    printf("ser: %s\n", js);
    R b = (R) json(js);
    printf("bind: %ld\n", b.Big);
    dict d = json("{\"Big\": 9007199254740993, \"Neg\": -9223372036854775807}");
    printf("dict: %ld %ld json=%s\n", (long) d.Big, (long) d.Neg, json(d));
    dict u = json("{\"e\": \"\\ud83d\\ude00\", \"b\": \"\\u00e9\"}");
    const char *e = (char *) u.e;
    for (int i = 0; e[i]; i++) printf("%02x ", (unsigned char) e[i]);
    printf("| %s\n", (char *) u.b);
    return 0;
}
