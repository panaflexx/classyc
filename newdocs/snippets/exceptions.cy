/* Exceptions are classes: hierarchy, catch order, finally, rethrow, Inner, guards. */
#include <stdio.h>
#include "list.h"

class LedgerError : Exception {
    LedgerError(String m) : base(m) { }
    LedgerError(String m, Exception *inner) : base(m, inner) { }
};
class Declined : LedgerError {
    long Short;
    Declined(long s) : base("declined") { Short = s; }
    override String ToString() { return f"declined, short by {Short}"; }
};

void withdraw(long have, long want) { if (want > have) throw new Declined(want - have); }

int parse(String s) {
    try {
        if (s.Empty()) throw new ValueException("empty");
        return 1;
    } catch (ValueException e) {
        throw new LedgerError("bad input", e);       /* e becomes Inner */
    }
}

int main() {
    try { withdraw(10, 25); }
    catch (Declined e) { printf("1. %s (a %s, line %d)\n", e.ToString(), e.GetType().Name, e.Line); }

    try { parse(""); }
    catch (LedgerError e) { printf("2. %s, inner: %s\n", e.Message, e.Inner.ToString()); }

    /* finally always runs; throw; rethrows to the next handler */
    try {
        try { withdraw(0, 1); }
        catch (Exception e) { printf("3. inner handler rethrows\n"); throw; }
        finally { printf("3. finally\n"); }
    } catch (Exception e) { printf("3. outer caught %s\n", e.GetType().Name); }

    /* runtime guards throw objects too */
    int zero = 0;
    int arr[3] = {1, 2, 3};
    int i = 5;
    Exception *none = 0;
    try { printf("%d\n", 10 / zero); } catch (ArithmeticException e) { printf("4. %s\n", e.ToString()); }
    try { printf("%d\n", arr[i]); } catch (OutOfBoundsException e) { printf("5. %s\n", e.ToString()); }
    try { printf("%s\n", none.Message); } catch (NullException e) { printf("6. %s\n", e.ToString()); }
    auto xs = List<int>();
    try { xs.Get(3); } catch (Exception e) { printf("7. %s\n", e.ToString()); }
    return 0;
}
