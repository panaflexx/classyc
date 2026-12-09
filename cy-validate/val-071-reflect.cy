/* val-071-reflect.cy — [[reflect]] method tables and Invoke (OOP 5c).
 *
 *   [[reflect]] class C { ... }     C's TypeInfo lists its methods
 *   t.Methods[i] / t.NMethods       MethodInfo: Name, DeclaringType, Return,
 *                                   Params, NParams, Static
 *   t.Method ("Name")               looks in C, then its bases; 0 if absent
 *   (T) m.Invoke (obj, args...)     typed at the call site: each argument is
 *                                   passed with its static type, the cast
 *                                   picks the result type
 *
 * Numbers widen (int -> long, int -> double); a pointer converts to a base
 * pointer, or to a derived pointer when the object really is one.  A wrong
 * argument count or type, the wrong kind of object, or a result that can't
 * convert throws ArgumentException; a null object throws NullException.
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-071-reflect.cy -eg
 */
#include <stdio.h>
#include <string.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

[[reflect]]
class Account {
    String Owner;
    long Balance;
    Account(String o, long b) { Owner = o; Balance = b; }
    virtual String Kind() { return "account"; }
    long Deposit(long amount) { Balance += amount; return Balance; }
    String Summary(String prefix) { return f"{prefix}{Owner}: {Balance}"; }
    double Rate(double years) { return Balance / years; }
    Account *Me() { return this; }
    static int Version() { return 3; }
};

[[reflect]]
class Savings : Account {
    Savings(String o) : base(o, 100) {}
    override String Kind() { return "savings"; }
    int Lock(int days) { return days * 2; }
};

class Plain { int X; };

int main() {
    Account *a = new Account("ann", 10);
    Savings *s = new Savings("sam");
    Plain *p = new Plain();
    TypeInfo *ta = typeinfo<Account>();
    TypeInfo *ts = typeinfo<Savings>();

    printf("Account methods:");
    for (int i = 0; i < ta.NMethods; i++) printf(" %s", ta.Methods[i].Name);
    printf("\n");
    check(ta.NMethods == 6 && ts.NMethods == 2, "method tables (constructors excluded)");
    MethodInfo *dep = ta.Method("Deposit");
    check(dep != 0 && dep.NParams == 1 && strcmp(dep.Params[0].Name, "long") == 0
          && strcmp(dep.Return.Name, "long") == 0 && dep.DeclaringType == ta, "MethodInfo fields");
    check(ts.Method("Summary") == ta.Method("Summary") && ts.Method("Nope") == 0,
          "Method() searches bases");

    check((long) dep.Invoke(a, 5) == 15 && a.Balance == 15, "int argument widened to long");
    check(strcmp((String) ta.Method("Summary").Invoke(a, "> "), "> ann: 15") == 0, "String in and out");
    check(strcmp((String) ta.Method("Kind").Invoke(s), "savings") == 0, "virtual dispatch");
    check((int) ts.Method("Lock").Invoke(s, 4) == 8, "derived method");
    check((double) ta.Method("Rate").Invoke(s, 4) == 25.0, "double result");
    check((Savings *) ta.Method("Me").Invoke(s) == s, "downcast result (object is a Savings)");
    check((int) ta.Method("Version").Invoke(0) == 3, "static method");

    int caught = 0;
    try { dep.Invoke(a); }
    catch (ArgumentException e) { caught++; check(strstr(e.Message, "takes 1 argument(s), got 0") != 0, "count error"); }
    try { dep.Invoke(a, "x"); }
    catch (ArgumentException e) { caught++; check(strstr(e.Message, "argument 1 is String") != 0, "type error"); }
    try { ts.Method("Lock").Invoke(a, 1); }
    catch (ArgumentException e) { caught++; check(strstr(e.Message, "invoked on a Account") != 0, "wrong object"); }
    try { ta.Method("Kind").Invoke(p); }
    catch (ArgumentException e) { caught++; }
    try { Savings *x = (Savings *) ta.Method("Me").Invoke(a); }
    catch (ArgumentException e) { caught++; check(strstr(e.Message, "not Savings*") != 0, "failed downcast"); }
    try { ta.Method("Kind").Invoke((Account *) 0); }
    catch (NullException e) { caught++; }
    check(caught == 6, "6 errors thrown");

    delete a; delete s; delete p;
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
