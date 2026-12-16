#include <stdio.h>
class Tag { String Name; Tag(String n) { Name = n; } };
int main() {
    String a = 0;
    Tag *t = new Tag(f"dyn{1}");
    a = t.Name;                       /* assignment, no try */
    delete t;
    printf("A assign-then-delete: '%s'\n", a);

    String b = 0;
    try { Tag *u = new Tag(f"dyn{2}"); b = u.Name; delete u; } catch (Exception e) { }
    printf("B inside try: '%s'\n", b);

    String c = 0;
    try { throw new KeyException(f"msg{3}"); } catch (KeyException e) { c = e.Message; }
    printf("C from handler: '%s'\n", c);

    String d = 0;
    try { throw new KeyException(f"msg{4}"); } catch (KeyException e) { String m = e.Message; d = m; }
    printf("D via local: '%s'\n", d);

    String g = 0;
    try { throw new KeyException(f"msg{5}"); } catch (KeyException e) { g = e.Message + ""; }
    printf("G documented copy: '%s'\n", g);
    return 0;
}
