#include <stdio.h>
class Inner { int A; String S; };
int main() {
    String srcs[4] = { "{\"A\":1,\"S\":\"\"}", "{\"A\":1,\"S\":\"x\"}", "{\"A\":1,\"S\":null}", "{\"S\":\"\",\"A\":2}" };
    for (int k = 0; k < 4; k++) {
        try { Inner i = (Inner) json(srcs[k]); printf("%s -> A=%d S=[%s]\n", srcs[k], i.A, i.S); }
        catch (Exception e) { printf("%s -> %s\n", srcs[k], e.Message); }
    }
    dict d = json("{\"S\":\"\"}");
    printf("in=%d\n", "S" in d);
    return 0;
}
