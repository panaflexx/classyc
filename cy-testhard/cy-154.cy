/* Test 154: Reflection: Invoke with conversions and bad arguments */
#include <stdio.h>
[[reflect]]
class Account {
    String Owner;
    long Balance;
    long Deposit(long amt) { Balance += amt; return Balance; }
    String Hello(String who) { return f"hi {who} from {Owner}"; }
    double Half(double x) { return x / 2; }
};
int main() {
    Account *a = new Account();
    a.Owner = "ann";
    TypeInfo *t = typeinfo<Account>();
    printf("%d methods, %d fields\n", t.NMethods, t.NFields);
    long b = (long) t.Method("Deposit").Invoke(a, 10);
    b = (long) t.Method("Deposit").Invoke(a, 5);
    String h = (String) t.Method("Hello").Invoke(a, "bob");
    double d = (double) t.Method("Half").Invoke(a, 7);
    printf("%ld %s %.1f\n", b, h, d);
    try { t.Method("Deposit").Invoke(a, "oops"); } catch (Exception e) { printf("%s\n", e.Message); }
    try { t.Method("Deposit").Invoke(NULL, 1); } catch (NullException e) { printf("null obj\n"); }
    printf("%d\n", t.Method("Nope") == NULL);
    delete a;
    return 0;
}
