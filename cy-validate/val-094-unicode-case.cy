/* val-094-unicode-case.cy — validation for String.Upper() / Lower():
 *   Unicode simple (one-to-one) case mapping from UnicodeData.txt, the same
 *   as C#'s ToUpperInvariant / ToLowerInvariant: Latin, Greek, Cyrillic and
 *   supplementary-plane letters map; "ß" stays "ß"; no Turkish rules; a
 *   mapping may change the byte length (2 -> 3, 3 -> 1); emoji, symbols and
 *   bytes that aren't well-formed UTF-8 pass through unchanged.
 */

#include <stdio.h>
#include <string.h>
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
int main() {
    String g = "Schöne Grüße";
    check(g.Upper() == "SCHÖNE GRÜßE", f"German upper keeps ß: {g.Upper()}");
    check(g.Lower() == "schöne grüße", f"German lower: {g.Lower()}");
    String gr = "Αλφάβητο", cy = "Привет";
    check(gr.Upper() == "ΑΛΦΆΒΗΤΟ", f"Greek: {gr.Upper()}");
    check(cy.Lower() == "привет" && cy.Upper() == "ПРИВЕТ", "Cyrillic");
    String grow = "ɐ";                       /* U+0250, 2 bytes -> U+2C6F, 3 bytes */
    String gu = grow.Upper();
    check(gu == "Ɐ" && strlen(gu) == 3, "upper that grows 2 -> 3 bytes");
    String shrink = "K";                     /* KELVIN SIGN U+212A -> 'k' */
    check(shrink.Lower() == "k" && strlen(shrink.Lower()) == 1, "Kelvin sign lowers to ASCII k");
    String emoji = "ok 🙂 ✓";
    check(emoji.Upper() == "OK 🙂 ✓", "emoji and symbols unchanged");
    String bad = "a\xff\xc3(b";              /* invalid bytes pass through */
    String bu = bad.Upper();
    check(strlen(bu) == 5 && bu == "A\xff\xc3(B", "invalid UTF-8 kept byte for byte");
    String trunc = "x\xc3";
    check(trunc.Upper() == "X\xc3", "truncated sequence at end");
    String empty = "", nul = null;
    check(empty.Upper() == "" && nul.Lower() == "", "empty and null");
    String mixed = "aÄbÖ";
    String many = "";
    for (int i = 0; i < 1000; i++) many = many + mixed;
    check(many.Upper().Length() == 4000 && many.Upper().Lower() == many.Lower(), "long mixed text round trip");
    String deseret = "𐐨";                    /* U+10428 -> U+10400, 4 bytes */
    check(deseret.Upper() == "𐐀", "supplementary plane");
    String turk = "Iı";
    check(turk.Lower() == "iı" && turk.Upper() == "II", "no Turkish rules: I->i, dotless i->I");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
