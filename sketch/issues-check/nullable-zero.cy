/* EXPECT run
 * int? 0 is a value and NULL is not.
 * String? is String: a null pointer has no value, a real "" does,
 * and the null still compares equal to "".
 */
#include <stdio.h>

int main() {
    int? z = 0;
    int? n = NULL;
    int? nl = null;
    printf("z has=%d val=%d\n", z.HasValue, z.Value);
    printf("NULL has=%d\n", n.HasValue);
    printf("null has=%d\n", nl.HasValue);

    String s = null;
    String? t = null;
    String? u = "";
    printf("s_eq_empty=%d s_eq_0=%d\n", s == "", s == 0);
    printf("t has=%d u has=%d u_eq=%d\n", t.HasValue, u.HasValue, u.Value == "");

    String sv = "hi";
    String? o = sv;
    printf("from_var has=%d eq=%d\n", o.HasValue, o.HasValue && o.Value == "hi");
    if (s.HasValue || !(s == "") || !(s == 0)) return 1;
    if (t.HasValue || !u.HasValue || !(u.Value == "")) return 1;
    if (!o.HasValue || !(o.Value == "hi")) return 1;
    String shown = t ?? "none";
    if (!(shown == "none")) return 1;
    return 0;
}
