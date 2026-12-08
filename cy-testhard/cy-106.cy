/* Test 106: Exception with custom types and catch ordering */
#include <stdio.h>

class MyError {
    int code;
    String msg;
    MyError(int c, String m) { this.code = c; this.msg = m; }
};

int risky(int n) {
    if (n < 0) throw new RuntimeException("negative");
    if (n == 0) throw new NullException("zero");
    if (n > 100) throw new OutOfBoundsException("too large");
    return n * 2;
}

int main() {
    int tests[] = {-1, 0, 50, 150};

    for (auto n in tests) {
        try {
            int r = risky(n);
            printf("risky(%d) = %d\n", n, r);
        } catch (NullException e) {
            printf("caught NullException: %s\n", e.Message);
        } catch (OutOfBoundsException e) {
            printf("caught OutOfBoundsException: %s\n", e.Message);
        } catch (RuntimeException e) {
            printf("caught RuntimeException: %s\n", e.Message);
        } catch (Exception e) {
            printf("caught base Exception: type=%s, msg=%s\n", e.GetType().Name, e.Message);
        }
    }

    return 0;
}
