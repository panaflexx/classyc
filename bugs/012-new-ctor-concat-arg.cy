/* bugs/012-new-ctor-concat-arg.cy
 *
 * String concatenation as a constructor argument aborts the COMPILER:
 *   new Named((String)"item-" + 1, 9)
 * kills classyc with "ERROR: invalid r->code = 131" (N_CONCAT reaching the
 * statement dispatch in check) + abort().  The same expression outside a
 * `new` argument list is fine, and a non-concat ctor argument is fine.
 *
 * Workaround: bind the concatenation to a variable first:
 *   String label = (String)"item-" + 1;
 *   auto n = new Named(label, 9);
 *
 * Pre-existing on HEAD (verified 2026-08-15); not related to the
 * defer-across-throw shadow stack work.
 *
 * Cause: check rewrites a String `+` to N_CONCAT, and lowering `new`
 * re-checks its arguments; the main check switch had no N_CONCAT case.
 * Fixed 2026-12-11 (src/check.c: an N_CONCAT met again is checked as the
 * N_ADD it came from).  Since the abort, the message was lost too: it went
 * to buffered stdout.
 */

#include <stdio.h>
#include <string.h>

class Named {
    String name;
    int id;
    Named(String name, int id) { this.name = name; this.id = id; }
    ~Named() { }
};

int main() {
    auto n = new Named((String)"item-" + 1, 9);  // the compiler used to abort here
    defer delete n;
    String s = "b";
    auto m = new Named(s + "-" + 2 + f"/{3}", 4) { .id = 5 };   // String + String, f-string, initializer
    defer delete m;
    printf("ok %s %s %d\n", n->name, m->name, m->id);
    return strcmp(n->name, "item-1") == 0 && strcmp(m->name, "b-2/3") == 0 && m->id == 5 ? 0 : 1;
}
