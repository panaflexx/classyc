/* bugs/040-class-string-array-uaf.cy
 *
 * A fixed-size String array field in a class (`String Tags[3];`) does not
 * own its elements: `a.Tags[i] = f"..."` stores the arena-tracked pointer
 * without calling c2m_str_own, and neither copy nor destruction walks array
 * members.  Once the constructing function returns (or its loop ends), every
 * element in Tags[] is freed -> use-after-free garbage.
 *
 * Expected output: every line PASS, exit 0.   Found 2026-12-13.
 * Fixed 2026-12-13 (src/check.c + src/gen.c: fixed_array_leaf extends
 * class_string_member_store_p, func_owner_lvalue_p, class_value_owns_p,
 * class_value_destroy_p, gen_value_copy_fields, and
 * gen_class_string_members_drop to handle fixed-size String/Func/class arrays).
 */
#include <stdio.h>

int passed = 0, failed = 0;
void check(int ok, const char *what) {
    printf("  %s  %s\n", ok ? "PASS" : "FAIL", what);
    if (ok) passed++; else failed++;
}

class ArrHolder {
    String Tags[3];
    int N;
};

ArrHolder make_holder(int id) {
    ArrHolder a;
    a.Tags[0] = f"tag0-{id:04d}-0123456789abcdef";
    a.Tags[1] = f"tag1-{id:04d}-0123456789abcdef";
    a.Tags[2] = f"tag2-{id:04d}-0123456789abcdef";
    a.N = id;
    return a;
}

void churn(void) {
    for (int i = 0; i < 400; i++) {
        String s = f"ZZZZZZ-{i:04d}-zzzzzzzzzzzzzzzz";
        (void) s;
    }
}

int main(void) {
    ArrHolder a = make_holder(7);
    churn();
    check(a.Tags[0] == "tag0-0007-0123456789abcdef", "Tags[0] survives helper return + churn");
    check(a.Tags[1] == "tag1-0007-0123456789abcdef", "Tags[1] survives helper return + churn");
    check(a.Tags[2] == "tag2-0007-0123456789abcdef", "Tags[2] survives helper return + churn");

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
