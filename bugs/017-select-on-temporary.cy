/* bugs/017-select-on-temporary.cy
 *
 * Select<U> on a temporary List doesn't compile: "lvalue required as unary &
 * operand".  Other methods chain on temporaries (xs.Take(2).Count() works).
 * Workaround: put the temporary in a local first.
 *
 * Expected output: n1 n2.   Found 2026-12-11.
 * Fixed 2026-12-11 (src/check.c: the `this` argument a generic-method call puts
 * in may be the address of a class temporary; gen already destroys it after
 * the call).
 */
#include <stdio.h>
#include "list.h"

int main() {
    auto xs = List<int>(); xs.Add(1); xs.Add(2); xs.Add(3);
    auto labels = xs.Take(2).Select<String>((int x) => f"n{x}");
    printf("%s %s\n", labels[0], labels[1]);
    return labels.Count() == 2 ? 0 : 1;
}
