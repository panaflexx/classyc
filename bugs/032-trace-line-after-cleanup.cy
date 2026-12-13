/* bugs/032-trace-line-after-cleanup.cy
 *
 * The stack trace of an uncaught exception points at the wrong line when the
 * throwing function owns a class value with a destructor (here Esc, which
 * owns a String).  The function's cleanup frame catches the exception, runs
 * the destructor and rethrows, and the trace hook walks the stack only then,
 * so the frame shows the destructor call's line (the declaration of e,
 * line 22) instead of the throw (line 23).  The trace should be taken at
 * the original throw.
 *
 * Run with -g.  Expected: "at main()  [032-trace-line-after-cleanup.cy:23]".
 * The program exits 1 either way (the exception is uncaught on purpose), so
 * run-bugs.sh always counts it as failed: check the line by eye.
 * Found 2026-12-12.  OPEN.
 */
#include <stdio.h>

class Esc { String S; };
class Inner { int A; String S; };

int main() {
    Esc e;
    Inner bad = (Inner) json("{\"A\": 1}");   /* strict bind: KeyException */
    return 0;
}
