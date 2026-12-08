/* oop-2b-exceptions.cy — OOP 2b/3d: exceptions are objects.
 * throw new E(...), catch (E e) by type, catch (Exception e) sees the
 * object (GetType, as), rethrow with `throw e;` and `throw;`, the handler
 * owns (and deletes) the object.
 * Expect ALL PASSED in -eg / -el and AOT.  -ei stops at "unmatched clause":
 * a nested try in one function does not re-raise under the interpreter
 * (true before 2b too).
 *   ./bin/classyc -I include sketch/oop-2b-exceptions.cy -eg
 */
#include <stdio.h>
#include <string.h>

int live = 0;   /* exception objects alive */

class ParseException : Exception {
    int Col;
    ParseException(String m, int c) : base(m) { Col = c; live++; }
    ~ParseException() { live--; }
};
class IoError : Exception {
    const char *Path;
    IoError(const char *p) : base("io") { Path = p; live++; }
    ~IoError() { live--; }
};
class MyKeyError : Exception { MyKeyError(String m) : base(m) { } };

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

void parse(int n) { if (n > 2) throw new ParseException("unexpected '}'", n); }
void open_file(const char *p) { throw new IoError(p); }

int classify(int which) {
    try {
        if (which == 0) parse(42);
        if (which == 1) open_file("/etc/x");
        if (which == 2) throw new MyKeyError("no key");
        return 0;
    } catch (ParseException e) {
        return e.Col;
    } catch (IoError e) {
        return strcmp(e.Path, "/etc/x") == 0 ? 1 : -1;
    } catch (Exception e) {
        return e is MyKeyError ? 2 : -2;
    }
}

int rethrow_inner(int bare) {
    try {
        parse(7);
    } catch (ParseException e) {
        e.Col = 8;
        if (bare) throw;               /* rethrow the handled exception */
        throw e;                       /* same object travels outward */
    }
    return 0;
}

int main() {
    check(classify(0) == 42 && live == 0, "catch by class, field access, object freed");
    check(classify(1) == 1 && live == 0, "second class clause");
    check(classify(2) == 2, "catch (Exception e) then e is MyKeyError");
    check(classify(3) == 0, "no throw");

    int got = 0;
    try { parse(5); }
    catch (Exception e) {
        got = e.GetType() == typeinfo<ParseException>() && strcmp(e.GetType().Name, "ParseException") == 0
              && (e as ParseException).Col == 5 && strcmp(e.Message, "unexpected '}'") == 0
              && e.Line > 0 && e.File != 0;
    }
    check(got && live == 0, "catch-all sees the object, its type, message and site");

    int col = 0;
    try { rethrow_inner(0); } catch (ParseException e) { col = e.Col; }
    check(col == 8 && live == 0, "throw e keeps the object alive until the outer handler ends");
    col = 0;
    try { rethrow_inner(1); } catch (ParseException e) { col = e.Col; }
    check(col == 8 && live == 0, "throw; rethrows the same object");

    int unmatched = 0;
    try {
        try { open_file("a"); } catch (ParseException e) { unmatched = -1; }
    } catch (IoError e) { unmatched = 1; }
    check(unmatched == 1 && live == 0, "unmatched clause passes the object outward");

    int replaced = 0;
    try {
        try { parse(9); } catch (ParseException e) { open_file("b"); }
    } catch (IoError e) { replaced = live; }
    check(replaced == 1 && live == 0, "throw from a handler frees the handled object");

    for (int i = 0; i < 3; i++) {
        try { parse(10); } catch (ParseException e) { if (i == 1) break; continue; }
    }
    check(live == 0, "break/continue out of a handler frees the object");

    printf("%s\n", fails ? "FAILED" : "ALL PASSED");
    return fails;
}
