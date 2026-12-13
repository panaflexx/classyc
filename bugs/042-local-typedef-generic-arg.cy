/* bugs/042-local-typedef-generic-arg.cy
 *
 * A block-scoped `typedef` used as a generic type argument (`List<StrList>`,
 * `List<IntFn>`) fails to compile with `unknown type StrList` inside
 * include/list.h.  Generic specialization hoists the specialized class
 * definition to file scope, where the function-local typedef is not visible.
 * Workaround: declare the typedef at file scope.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (src/parser.c: record block-scoped typedefs and inject a
 * copy into pending_lambdas right before a generic specialization that names
 * them, preserving declaration order after any generic types they alias).
 */
#include <stdio.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

int main(void) {
    typedef List<String> StrList;
    List<StrList> rows;
    StrList r;
    r.Add(f"cell-0");
    rows.Add(move r);
    check(rows.Count() == 1 && rows[0][0] == "cell-0",
          "block-scoped typedef usable as generic type argument");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
