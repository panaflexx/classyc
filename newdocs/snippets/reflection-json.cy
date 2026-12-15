/* TypeInfo, [[reflect]] method tables and Invoke, json() both ways. */
#include <stdio.h>
#include "list.h"

[[reflect]]
class Account {
    String Owner;
    long Cents;
    Account(String o, long c) { Owner = o; Cents = c; }
    void Deposit(long c) { Cents += c; }
    String Greet(String who) { return f"hi {who}, I'm {Owner}"; }
};

class Point { int X; int Y; String Label; };

int main() {
    TypeInfo *t = typeinfo<Account>();
    printf("%s, %d fields:", t.Name, t.NFields);
    for (int i = 0; i < t.NFields; i++) printf(" %s:%s", t.Fields[i].Name, t.Fields[i].Type.Name);
    printf("\nmethods:");
    for (int i = 0; i < t.NMethods; i++) printf(" %s/%d", t.Methods[i].Name, t.Methods[i].NParams);
    printf("\n");

    /* Invoke: arguments go with their static types; the cast picks the result */
    Account *a = new Account("ann", 100);
    t.Method("Deposit").Invoke(a, 50);                  /* an int widens to long */
    String g = (String) t.Method("Greet").Invoke(a, "bob");
    printf("cents %ld, %s\n", a.Cents, g);
    try { t.Method("Deposit").Invoke(a, "lots"); }
    catch (ArgumentException e) { printf("%s\n", e.Message); }

    /* json() serializes any class from its field descriptors... */
    Point p; p.X = 1; p.Y = 2; p.Label = "origin-ish";
    String js = json(p);
    printf("%s\n", js);
    /* ...and binds JSON onto a type */
    Point q = (Point) json("{\"X\": 7, \"Y\": 8, \"Label\": \"parsed\"}");
    printf("%d %d %s\n", q.X, q.Y, q.Label);

    /* dict: dynamic JSON values */
    dict cfg = { "host": "localhost", "port": 8080, "tags": ["a", "b"] };
    defer delete cfg;
    cfg["debug"] = 1;
    printf("%s port %d, %s\n", (char *) cfg.host, (int) cfg.port, (char *) json(cfg));
    delete a;
    return 0;
}
