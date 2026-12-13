/* bugs/032-trace-line-after-cleanup.cy
 *
 * The stack trace of an uncaught exception points at the wrong line when the
 * throwing function owns a class value with a destructor (here Esc, which
 * owns a String).  The function's cleanup frame catches the exception, runs
 * the destructor and rethrows, and the trace hook walks the stack only then,
 * so the frame shows the destructor call's line (the declaration of e,
 * line 27) instead of the throw (line 28).  The trace should be taken at
 * the original throw.
 *
 * Self-checking: run normally, it compiles and runs itself again as a
 * child (BUG032_CHILD=1, compiler from $CLASSYC or ./bin/classyc, from the
 * project root) where the exception is uncaught on purpose, and checks that
 * the child's trace names main() at the throw's line.  Expected output:
 * every line PASS, exit 0.
 * Found 2026-12-12.
 * Fixed 2026-12-12: an original throw records the stack (cyexc.h capture
 * hook; src/classyc-stacktrace.h for the JIT, src/mir-aot-runtime.c for
 * AOT) and the uncaught report prints that.  The trace also kept only the
 * frames down to the cleanup: a throw in f() through a cleanup in main()
 * printed main alone.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class Esc { String S; };
class Inner { int A; String S; };

int main() {
    if (getenv("BUG032_CHILD") != NULL) {
        Esc e;
        Inner bad = (Inner) json("{\"A\": 1}");   /* strict bind: KeyException */
        return 0;
    }
    enum { EXPECT_LINE = __LINE__ - 3 };   /* the `Inner bad = ...` line */
    const char *cc = getenv("CLASSYC");
    char cmd[2048], line[512], want[128];
    snprintf(cmd, sizeof(cmd), "BUG032_CHILD=1 %s -g -I include '%s' -eg 2>&1",
             cc != NULL ? cc : "./bin/classyc", __FILE__);
    snprintf(want, sizeof(want), "032-trace-line-after-cleanup.cy:%d]", EXPECT_LINE);
    FILE *pp = popen(cmd, "r");
    check(pp != NULL, "child started");
    if (pp == NULL) return 1;
    int unhandled = 0, at_throw = 0;
    while (fgets(line, sizeof(line), pp) != NULL) {
        printf("    | %s", line);
        if (strstr(line, "Unhandled KeyException") != NULL) unhandled = 1;
        if (strstr(line, "at main()") != NULL && strstr(line, want) != NULL) at_throw = 1;
    }
    int status = pclose(pp);
    check(unhandled && status != 0, "child dies of the uncaught KeyException");
    check(at_throw, f"trace names main() at the throw: {want}");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
