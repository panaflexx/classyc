/* test-customexception.cy — verify user-defined exception classes work.
 *
 * Users create their own exceptions by deriving from Exception:
 *     class MyKeyError : Exception { MyKeyError(String m) : base(m) { } };
 *
 * and then use throw new MyKeyError(msg) / catch (MyKeyError e).
 *
 * Build & run:
 *   ./bin/classyc -g examples/test-customexception.cy -eg
 */

#include <stdio.h>

class MyKeyError : Exception { MyKeyError(String m) : base(m) { } };
class MyParseError : Exception { MyParseError(String m) : base(m) { } };

int main() {
    printf("=== user-defined exception test ===\n");

    /* 1. Throw and catch a user-defined exception. */
    printf("[1] custom exception (MyKeyError)\n");
    try {
        throw new MyKeyError("key 'foo' not present");
    } catch (MyKeyError e) {
        printf("    caught %s: msg=\"%s\"\n", e.GetType().Name, e.Message);
    }

    /* 2. Multiple custom exceptions + catch-all. */
    printf("\n[2] two custom exceptions + catch-all\n");
    for (int i = 0; i < 3; i++) {
        try {
            if (i == 0) throw new MyKeyError("missing key");
            if (i == 1) throw new MyParseError("bad syntax");
            /* i == 2: no throw */
            printf("    case %d: normal completion\n", i);
        } catch (MyKeyError e) {
            printf("    case %d: %s\n", i, e.GetType().Name);
        } catch (MyParseError e) {
            printf("    case %d: %s\n", i, e.GetType().Name);
        } catch (Exception e) {
            printf("    case %d: other %s\n", i, e.GetType().Name);
        }
    }

    /* 3. Uncaught custom exception (exits: Unhandled MyKeyError: ...). */
    /* Commented out by default — uncomment to observe the diagnostic.
    printf("\n[3] uncaught custom (expect abort)\n");
    throw new MyKeyError("this one escapes");
    */

    printf("\n=== done ===\n");
    return 0;
}
