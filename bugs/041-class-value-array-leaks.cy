/* bugs/041-class-value-array-leaks.cy
 *
 * Fixed-size arrays of class values that own Strings (without a user-written
 * destructor) never destroy their elements' Strings, leaking every element:
 *   - Stack arrays (`Person arr[2];`): create_decl's array-dtor path only
 *     checks for a user `__dtor_T`, skipping `class_value_destroy_p(T)`.
 *   - Class member arrays (`class Squad { Person Members[2]; };`):
 *     gen_class_string_members_drop only recurses into TM_CLASS fields,
 *     skipping TM_ARR of TM_CLASS.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (src/check.c + src/gen.c: stack arrays of class values
 * with class_value_destroy_p now synthesize __destroy(arr[i]) at scope exit,
 * and gen_class_string_members_drop loops over TM_ARR class members).
 */
#include <stdio.h>
#include <malloc.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}
long heap_bytes(void) { struct mallinfo2 m = mallinfo2(); return (long) m.uordblks; }

class Person { String Name; int Age; };
class Squad  { Person Members[2]; int N; };

int main(void) {
    /* 1. Stack array Person arr[2] */
    for (int round = 0; round < 2; round++) {
        long h0 = heap_bytes();
        for (int i = 0; i < 3000; i++) {
            Person arr[2];
            arr[0].Name = f"a0-{i:04d}-0123456789abcdef";
            arr[1].Name = f"a1-{i:04d}-0123456789abcdef";
            (void) arr[0].Name;
        }
        if (round == 1) {
            long grew = heap_bytes() - h0;
            check(grew < 16384, "stack array Person[2] destroys its Strings at scope exit");
            if (grew >= 16384) printf("    (grew %ld bytes)\n", grew);
        }
    }

    /* 2. Class member array Squad.Members[2] */
    for (int round = 0; round < 2; round++) {
        long h0 = heap_bytes();
        for (int i = 0; i < 3000; i++) {
            Squad sq;
            sq.Members[0].Name = f"m0-{i:04d}-0123456789abcdef";
            sq.Members[1].Name = f"m1-{i:04d}-0123456789abcdef";
            sq.N = i;
        }
        if (round == 1) {
            long grew = heap_bytes() - h0;
            check(grew < 16384, "class member array Person[2] destroys its Strings");
            if (grew >= 16384) printf("    (grew %ld bytes)\n", grew);
        }
    }

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
