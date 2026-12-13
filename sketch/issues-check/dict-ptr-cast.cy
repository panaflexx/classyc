/* EXPECT run
 * Numeric dict casts convert. A cast of a number leaf to char * throws
 * TypeException. Returns 1 if that cast does not throw.
 */
#include <stdio.h>

int main() {
    dict d = json("{\"n\": 42, \"g\": 2.5, \"s\": \"hi\"}");
    printf("dbl=%g intg=%d\n", (double)d.n, (int)d.g);
    printf("str=%s\n", (char *)d.s);
    int threw = 0;
    try {
        char *p = (char *)d.n;
        printf("num_as_ptr=%p\n", (void *)p);
    } catch (Exception e) {
        threw = 1;
        printf("num cast threw: %s\n", e.ToString());
    }
    if (!threw) return 1;
    return 0;
}
