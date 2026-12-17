/* bugs/057: String.Trim stripped ANSI colour codes.
 * Trim removed every byte <= ' ', so the ESC (0x1B) that starts a colour
 * code was trimmed away and the terminal printed "[1;33m" as text.  Found by
 * the dungeon example, whose journal lines start with a colour.  Trim now
 * strips only whitespace, as C#'s Trim does in ASCII: space, \t \n \v \f \r. */
#include <stdio.h>
#include <string.h>

static int fails = 0;

static void expect(String got, const char *want, const char *what) {
    if (strcmp((const char *) got, want) != 0) {
        printf("FAIL %s: got \"%s\"\n", what, (const char *) got);
        fails++;
    }
}

int main() {
    String colour = "\033[1;33mThe journal:\033[0m";
    expect((" \n" + colour + "\t ").Trim(), "\033[1;33mThe journal:\033[0m", "leading ESC kept");
    expect(" \t\n\v\f\r word \r\f\v\n\t ".Trim(), "word", "all six whitespace bytes go");
    expect(((String) "\x01" "ctrl" "\x02").Trim(), "\x01" "ctrl" "\x02", "other control bytes are text");
    expect("   ".Trim(), "", "only whitespace");
    expect("".Trim(), "", "empty");
    if (fails == 0) printf("ok\n");
    return fails;
}
