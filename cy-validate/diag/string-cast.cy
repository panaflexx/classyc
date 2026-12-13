/* (String) x: text, numbers, ToString() classes, T? and void * convert;
   a pointer or class value with no ToString() is an error (it would only
   reinterpret bits). */
#include <stdio.h>
#include "list.h"

class P { int X; };
class Q { int X; String ToString() { return f"Q{X}"; } };

int main() {
    P p;
    Q q;
    int n = 3, *ip = &n;
    double d = 1.5;
    void *vp = NULL;
    char *cp = "c";
    auto l = List<int>();
    String ok = (String) n + (String) d + (String) q + (String) &q + (String) cp + (String) vp
                + (String) 0 + (String) &l;
    String a = (String) &p;                                  /* WARN */
    String b = (String) ip;                                  /* WARN */
    String c = (String) p;                                   /* WARN */
    printf("%s %s %s %s\n", ok, a, b, c);
    return 0;
}
