/* oop-2b-exceptions.cy — OOP 2b: exceptions as classes.
 * throw new E(...), catch (E e) by type, catch-all sees e.type / e.obj,
 * rethrow, the handler owns (and deletes) the object, id form unchanged.
 * Expect ALL PASSED in -eg / -el and AOT.  -ei stops at "unmatched clause":
 * a nested try in one function does not re-raise under the interpreter (also
 * true for the id form before 2b).
 *   ./bin/classyc -I include sketch/oop-2b-exceptions.cy -eg
 */
#include <stdio.h>
#include <string.h>

int live = 0;   /* exception objects alive */

class ParseException {
    String msg; int line;
    ParseException(String m, int l) { msg = m; line = l; live++; }
    ~ParseException() { live--; }
};
class IoError {
    const char *path;
    IoError(const char *p) { path = p; live++; }
    ~IoError() { live--; }
};
enum { MyKeyError = 100 };

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

void parse(int n) { if (n > 2) throw new ParseException("unexpected '}'", n); }
void open_file(const char *p) { throw new IoError(p); }

int classify(int which) {
    try {
        if (which == 0) parse(42);
        if (which == 1) open_file("/etc/x");
        if (which == 2) throw(MyKeyError, "no key");
        return 0;
    } catch (ParseException e) {
        return e.line;
    } catch (IoError e) {
        return strcmp(e.path, "/etc/x") == 0 ? 1 : -1;
    } catch (Exception e) {
        return e.id == MyKeyError ? 2 : -2;
    }
}

int rethrow_inner() {
    try {
        parse(7);
    } catch (ParseException e) {
        e.line = 8;
        throw e;                       /* same object travels outward */
    }
    return 0;
}

int main() {
    check(classify(0) == 42 && live == 0, "catch by class, field access, object freed");
    check(classify(1) == 1 && live == 0, "second class clause");
    check(classify(2) == 2, "id form still works next to class clauses");
    check(classify(3) == 0, "no throw");

    int got = 0;
    try { parse(5); }
    catch (Exception e) {
        got = (e.type == typeinfo<ParseException>()) && strcmp(e.type.Name, "ParseException") == 0
              && ((ParseException*) e.obj).line == 5 && strcmp(e.msg, "unexpected '}'") == 0;
    }
    check(got && live == 0, "catch-all sees type, obj and msg; object freed");

    int line = 0;
    try { rethrow_inner(); } catch (ParseException e) { line = e.line; }
    check(line == 8 && live == 0, "rethrow keeps the object alive until the outer handler ends");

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
