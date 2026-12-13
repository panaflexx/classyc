/* bugs/043-positional-replace-writeback.cy
 *
 * s.Replace(pos, len, text) writes its result back into the receiver
 * (src/gen.c, SM_REPLACE: "replace mutates in place"), with a bare register
 * or memory store that skips reference counting.  When the receiver is a
 * field (d->Title.Replace(...)) the field is left holding a String that the
 * calling scope frees on return: a use-after-free (prints garbage here).
 *
 * The write-back itself is undocumented (03-strings only says "positional,
 * pairs with Find") and unlike Replace(old, new), Substr, Upper..., which
 * return a new String and leave the receiver alone.  An alias isn't
 * changed (String v = u; u.Replace(...) changes u, not v), so it is a
 * reassignment, not a mutation.  examples/string_methods_test.cy relies on
 * it.  Either way a field must not end up dangling.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (src/gen.c, SM_REPLACE): like every other String method
 * it returns a new String and leaves the receiver alone.
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class Doc { String Title; };

void Touch(Doc *d) { String r = d->Title.Replace(0, 1, "X"); }

int main() {
    Doc d;
    d.Title = f"title-{42}";
    Touch(&d);
    for (int i = 0; i < 50; i++) { String junk = f"junkjunkjunk{i}"; }
    check(d.Title == "title-42", "a field receiver of positional Replace is unchanged");
    String u = "Schöne Grüße";
    String r = u.Replace(7, 5, "Welt");
    check(r == "Schöne Welt" && u == "Schöne Grüße", "returns a new String; receiver unchanged");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
