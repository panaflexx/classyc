/* Test 145: Single-letter class names as generic arguments.  P and R work;
   a class named like a type parameter the generics use (T, U, K, V, G)
   gets an error asking to rename it. */
#include <stdio.h>
#include "list.h"
#include "map.h"
class P { int A; };
class R { String S; };
int main() {
    List<P> ps;
    P one; one.A = 1;
    ps.Add(one);
    auto ts = List<R>();
    R t; t.S = "tee";
    ts.Add(t);
    auto m = Map<String, P>();
    m["k"] = one;
    printf("%d %d %d\n", (int) ps.Count(), (int) ts.Count(), m["k"].A);
    return 0;
}
