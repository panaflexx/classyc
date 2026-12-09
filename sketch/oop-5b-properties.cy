/* oop-5b-properties.cy — OOP 5b: properties (C# syntax, no keyword).
 *   T P { get { ... } set { ... } }    accessors with bodies; `value` in set
 *   T P { get => e; set => s; }        expression-bodied accessors
 *   T P { get; set; } = init;          auto-property (hidden field)
 *   T P { get; }                       read-only; assignable in constructors
 *   T P => e;                          read-only, computed
 * Also field initializers (`int Lim = 100;`), which now run in every
 * constructor -- they were ignored before.
 * Expect ALL PASSED in -eg / -ei / -el and AOT.
 *   ./bin/classyc -I include sketch/oop-5b-properties.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

/* ---- every accessor form -------------------------------------------- */
class Temperature {
    double celsius;
    double Fahrenheit {
        get { return celsius * 9 / 5 + 32; }
        set { celsius = (value - 32) * 5 / 9; }
    }
    double Kelvin => celsius + 273.15;
    double Rankine { get => Kelvin * 9 / 5; set => celsius = value * 5 / 9 - 273.15; }
    int Samples { get; set; }
    String Site { get; }
    int Max { get; set; } = 100;
    Temperature(String site) { Site = site; }
    void Record(double c) { celsius = c; Samples++; }
};

/* ---- a setter that validates ---------------------------------------- */
class Account {
    long cents;
    long Balance {
        get { return cents; }
        set { if (value < 0) value = 0; cents = value; }
    }
};

/* ---- inheritance and virtual properties ------------------------------ */
class Shape {
    String Label { get; set; } = "shape";
    abstract double Area { get; }
    virtual String Kind => "shape";
    String Describe() { return f"{Kind} {Label} {Area}"; }
};
class Rect : Shape {
    double W { get; set; }
    double H { get; set; }
    Rect(double w, double h) { W = w; H = h; Label = "r"; }
    override double Area => W * H;
    override String Kind => "rect";
};
class Square : Rect {
    Square(double s) : base(s, s) { Label = "s"; }
    sealed override String Kind => "square";
};

/* ---- interface properties -------------------------------------------- */
interface Named { String Name { get; set; } int Length { get; } }
class Dog impl Named {
    String Name { get; set; } = "rex";
    int Length => strlen(Name);
};
class Robot impl Named {
    String id;
    String Name { get { return id; } set { id = "R-" + value; } }
    int Length { get { return 99; } }
};

/* ---- pointers, chains, collections, Func ----------------------------- */
class Node {
    int Value { get; set; }
    Node *Next { get; set; }
    Node(int v) { Value = v; }
};
class Pipeline {
    List<int> *Items { get; set; }
    Func<int(int)> Step { get; set; }
    int Runs;
};

/* ---- generic class with properties ------------------------------------ */
class Cell<T> { T Value { get; set; } T Peek => Value; };

/* ---- field initializers ------------------------------------------------ */
int next_id = 0;
class Ticket { int Id = ++next_id; String Owner = "nobody"; int Seats = 2; Ticket() { Seats++; } };
class Plain { int Lim = 100; String Tag = "plain"; };

int main() {
    printf("=== OOP 5b: properties ===\n");

    Temperature *t = new Temperature("lab");
    t.Fahrenheit = 212;
    check(t.celsius == 100 && t.Fahrenheit == 212, "get/set with bodies");
    check(t.Kelvin == 373.15 && t.Rankine > 671.6 && t.Rankine < 671.7, "=> and get =>");
    t.Rankine = 491.67;
    check(t.celsius > -0.001 && t.celsius < 0.001, "set =>");
    t.Fahrenheit = 212;
    t.Record(20); t.Record(21); t.Samples += 10; t.Samples *= 2; t.Samples--;
    check(t.Samples == 23, "auto-property with ++ += *= --");
    check(strcmp(t.Site, "lab") == 0 && t.Max == 100, "get-only set in the constructor; initializer");

    Account a; a.Balance = 500; a.Balance -= 900;
    check(a.Balance == 0, "the setter clamps a negative value");

    Shape *s1 = new Rect(2, 3), *s2 = new Square(4);
    check(strcmp(s1.Describe(), "rect r 6") == 0, "abstract / override through Shape*");
    check(strcmp(s2.Describe(), "square s 16") == 0, "sealed override through Shape*");
    Rect *r = (Rect *) s1;
    r.W += 1; r.H *= 2;
    check(s1.Area == 18, "compound assignment then a virtual getter");

    Dog dog; Robot bot;
    Ref<Named> names[2];
    names[0] = &dog; names[1] = &bot;
    for (int i = 0; i < 2; i++) names[i].Name = "x" + names[i].Name;
    check(strcmp(dog.Name, "xrex") == 0 && strcmp(bot.Name, "R-x") == 0, "interface setter via Ref<I>");
    check(names[0].Length == 4 && names[1].Length == 99, "interface getter via Ref<I>");

    Node *head = new Node(1);
    head.Next = new Node(2);
    head.Next.Next = new Node(3);
    head.Next.Value += 10;
    head.Next.Next.Value++;
    int sum = 0;
    for (Node *n = head; n != NULL; n = n.Next) sum += n.Value;
    check(sum == 1 + 12 + 4, "chained receivers: a.Next.Value += 10");

    Pipeline *p = new Pipeline();
    p.Items = new List<int>();
    p.Step = x => x * 3;
    for (int i = 1; i <= 3; i++) p.Items.Add(p.Step(i));
    Func<int()> total = () => p.Items[0] + p.Items[1] + p.Items[2];
    check(total() == 18 && p.Items.Count() == 3, "List and Func properties; a closure reading them");

    Cell<int> ci; ci.Value = 41; ci.Value++;
    Cell<String> cs; cs.Value = "a"; cs.Value = cs.Value + "b";
    check(ci.Peek == 42 && strcmp(cs.Value, "ab") == 0, "generic class properties");

    check(strcmp(json(*head.Next.Next), "{\"Value\":4,\"Next\":null}") == 0, "json uses property names");
    TypeInfo *ti = typeinfo<Rect>();
    check(ti.NFields == 3 && strcmp(ti.Fields[0].Name, "Label") == 0 && strcmp(ti.Fields[2].Name, "H") == 0,
          "TypeInfo lists auto-properties by name");

    Ticket *k1 = new Ticket(), *k2 = new Ticket();
    Ticket local;
    check(k1.Id == 1 && k2.Id == 2 && local.Id == 3, "initializers run per object, in order");
    check(strcmp(k2.Owner, "nobody") == 0 && k2.Seats == 3, "initializers run before the constructor body");
    Plain pl; Plain arr[2];
    arr[1].Tag = arr[1].Tag + "!";
    check(pl.Lim == 100 && arr[0].Lim == 100 && strcmp(arr[1].Tag, "plain!") == 0,
          "initializers without a constructor (value, array)");

    delete t; delete s1; delete s2;
    delete head.Next.Next; delete head.Next; delete head;
    delete p.Items; delete p; delete k1; delete k2;
    printf(fails == 0 ? "ALL PASSED\n" : "%d FAILED\n", fails);
    return fails != 0;
}
