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
 * Run with -g.  Expected: "at main()  [032-trace-line-after-cleanup.cy:28]".
 * The program exits 1 either way (the exception is uncaught on purpose), so
 * run-bugs.sh always counts it as failed: check the line by eye.
 * Found 2026-12-12.
 * Fixed 2026-12-12: an original throw records the stack (cyexc.h capture
 * hook; src/classyc-stacktrace.h for the JIT, src/mir-aot-runtime.c for
 * AOT) and the uncaught report prints that.  The trace also kept only the
 * frames down to the cleanup: a throw in f() through a cleanup in main()
 * printed main alone.
 */
#include <stdio.h>

class Esc { String S; };
class Inner { int A; String S; };

int main() {
    Esc e;
    Inner bad = (Inner) json("{\"A\": 1}");   /* strict bind: KeyException */
    return 0;
}
