/* EXPECT run
 * Text == / != / ordering. String compared with char * warns and stays addresses.
 */
#include <stdio.h>

int main() {
    String b = f"b";
    String a = f"a";
    String a2 = f"a";
    printf("eq=%d ptr_eq=%d\n", a == a2, (char *)a == (char *)a2);
    printf("a<b=%d ptr_a<ptr_b=%d\n", a < b, (char *)a < (char *)b);
    printf("ne=%d\n", a != b);

    String z = "Z";
    String al = "a";
    String zee = "z";
    String eac = "é";
    printf("Z<a=%d z<e=%d\n", z < al, zee < eac);

    String hi = "hi";
    char buf[] = "hi";
    char *lit = "hi";
    printf("vs_buf=%d vs_lit=%d lit_id=%d\n", hi == buf, hi == lit, "hi" == "hi");
    printf("char_vs_char=%d\n", (char *)buf == lit);

    String n = null;
    printf("null_eq_empty=%d null_eq_0=%d null_eq_cast0=%d\n",
           n == "", n == 0, n == (String)0);

    printf("upper=%s\n", "  Schöne Grüße  ".Trim().Upper());
    return 0;
}
