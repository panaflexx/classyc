/* oop-3d-exceptions.cy — OOP 3d: built-in exceptions are classes.
 * Runtime guards raise Exception objects (NullException, ArithmeticException,
 * ...); user exceptions derive from Exception; virtual ToString; Inner;
 * File/Line filled at the throw; finally; throw; rethrow.
 * Expect ALL PASSED in -eg / -el and AOT.  -ei stops with
 * "Unhandled ConfigError": a nested try in one function does not re-raise
 * under the interpreter (pre-existing, see oop-2b-exceptions.cy).
 *   ./bin/classyc -I include sketch/oop-3d-exceptions.cy -eg
 */
#include <stdio.h>
#include <string.h>

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

class ConfigError : Exception {
    String Key;
    ConfigError(String key, Exception *inner) : base("bad config", inner) { Key = key; }
    override String ToString() { return "ConfigError(" + Key + "): " + Message; }
};

Exception *first = 0;   /* global: see the -O3 note in README-OOP */
int log_n = 0;
char log_buf[64];
void note(const char *s) { strcat(log_buf, s); log_n++; }

int divide(int a, int b) { return a / b; }
int *null_int(void) { return 0; }

int load(int fail) {
    try {
        note("t");
        if (fail) throw new ValueException("not a number");
        return 1;
    } finally {
        note("f");
    }
    return 0;
}

int main() {
    /* 1. a runtime guard raises a class object */
    int ok = 0;
    try { ok = *null_int(); }
    catch (Exception e) {
        ok = e is NullException && strcmp(e.GetType().Name, "NullException") == 0 && e.Line > 0;
    }
    check(ok, "null guard raises NullException with a Line");

    ok = 0;
    try { divide(1, 0); }
    catch (ArithmeticException e) { ok = strcmp(e.Message, "division by zero") == 0; }
    check(ok, "catch (ArithmeticException e) from a runtime guard");

    /* 2. catch order: specific before general */
    int which = 0;
    try { throw new KeyException("k"); }
    catch (ValueException e) { which = 1; }
    catch (KeyException e) { which = 2; }
    catch (Exception e) { which = 3; }
    check(which == 2, "first matching clause wins");

    /* 3. user class, Inner, virtual ToString */
    ok = 0;
    try {
        try { throw new IOException("disk full"); }
        catch (IOException e) { throw new ConfigError("path", e); }
    } catch (Exception e) {
        ConfigError *c = e as ConfigError;
        ok = c != 0 && strcmp(e.ToString(), "ConfigError(path): bad config") == 0
             && e.Inner != 0 && e.Inner is IOException
             && strcmp(e.Inner.Message, "disk full") == 0;
    }
    check(ok, "user exception wraps Inner; ToString is virtual");

    ok = 0;
    try { throw new KeyException("missing"); }
    catch (Exception e) { ok = strcmp(e.ToString(), "KeyException: missing") == 0; }
    check(ok, "default ToString is Type: Message");

    /* 4. finally runs on normal return and on throw */
    log_buf[0] = 0;
    int r = load(0);
    check(r == 1 && strcmp(log_buf, "tf") == 0, "finally runs when try returns");
    log_buf[0] = 0;
    ok = 0;
    try { load(1); } catch (ValueException e) { ok = strcmp(log_buf, "tf") == 0; }
    check(ok, "finally runs, then the exception propagates");

    log_buf[0] = 0;
    try { note("t"); throw new KeyException("x"); }
    catch (KeyException e) { note("c"); }
    finally { note("f"); }
    check(strcmp(log_buf, "tcf") == 0, "try / catch / finally order");

    /* 5. throw; keeps the same object */
    ok = 0;
    try {
        try { throw new TypeException("t"); }
        catch (TypeException e) { first = e; throw; }
    } catch (TypeException e) { ok = e == first; }
    check(ok, "throw; rethrows the same object");

    /* 6. File / Line record the throw site */
    ok = 0;
    int line = __LINE__ + 1;
    try { throw new RuntimeException("here"); }
    catch (Exception e) { ok = e.Line == line && strstr(e.File, "oop-3d-exceptions.cy") != 0; }
    check(ok, "File and Line are the throw site");

    printf("%s\n", fails ? "FAILED" : "ALL PASSED");
    return fails;
}
