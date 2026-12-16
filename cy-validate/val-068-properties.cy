/* val-068-properties.cy — OOP stage 5b: properties and field initializers.
 *
 * Properties use C# syntax with no keyword:
 *   T P { get { ... } set { ... } }   (`value` is the incoming value)
 *   T P { get => e; set => s; }
 *   T P { get; set; } = init;         auto-property
 *   T P { get; }                      read-only; assignable in constructors
 *   T P => e;                         read-only, computed
 * They lower to methods __get_P / __set_P, so inheritance, virtual /
 * override / abstract / sealed, interfaces and Ref<I> all work.  An
 * assignment to a property has no value (it can't be chained).
 * Field initializers run in every constructor, before its body.
 *
 * Covers: a settings object whose setters validate and raise an Event, a
 * shopping cart with computed totals, an interface property implemented
 * two ways, an inherited and overridden virtual property, String and
 * pointer properties, initializers with side effects, and loops of
 * property updates (getters and setters are inlined).
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-068-properties.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

/* ---- settings: validating setters that raise an event ------------------ */
class Settings {
    int volume = 50;
    String theme = "light";
    Event<void(String)> Changed;
    int Volume {
        get { return volume; }
        set {
            if (value < 0) value = 0;
            if (value > 100) value = 100;
            if (value == volume) return;
            volume = value;
            Changed("Volume");
        }
    }
    String Theme {
        get => theme;
        set { theme = value; Changed("Theme"); }
    }
    bool Loud => volume > 80;
};

class ChangeLog { String Text; int Count; void On(String what) { Text = Text + what + ";"; Count++; } };

/* ---- cart: computed properties over a list ---------------------------- */
class Item {
    String Name { get; }
    double Price { get; set; }
    int Qty { get; set; } = 1;
    double Total => Price * Qty;
    Item(String name, double price) { Name = name; Price = price; }
};

class Cart {
    List<owned Item *> *Items { get; } = new List<owned Item *>();
    double Discount { get; set; }
    double Subtotal {
        get {
            double s = 0;
            for (Item *it in Items) s += it.Total;
            return s;
        }
    }
    double Total => Subtotal * (1 - Discount);
    int Count => Items.Count();
    ~Cart() { delete Items; }                   /* the list deletes its Items */
};

/* ---- interface property, two implementations -------------------------- */
interface Sensor { double Reading { get; } String Unit { get; } }
class Thermo impl Sensor {
    double raw = 21.5;
    double Reading => raw;
    String Unit => "C";
};
class Baro impl Sensor {
    double Pa { get; set; } = 101325;
    double Reading { get { return Pa / 1000; } }
    String Unit { get; } = "kPa";
};

/* ---- inheritance and virtual properties ------------------------------- */
class Employee {
    String Name { get; set; }
    virtual double Pay => 1000;
    String Badge => Name + ":" + Pay;
};
class Manager : Employee {
    int Reports { get; set; }
    override double Pay => 1000 + 100 * Reports;
};

/* ---- initializers with side effects ----------------------------------- */
int serial = 0;
class Order { int Id = ++serial; String State = "new"; Order() { State = State + "!"; } };
class Batch : Order { int Size = 10; };

int main() {
    printf("=== val-068: properties ===\n");

    Settings *s = new Settings();
    ChangeLog log;
    s.Changed += log.On;
    s.Volume = 70;
    s.Volume = 70;               /* unchanged: no event */
    s.Volume = 250;              /* clamped */
    s.Theme = "dark";
    s.Volume -= 30;
    check(s.Volume == 70 && !s.Loud && strcmp(s.Theme, "dark") == 0, "validating setters");
    check(log.Count == 4 && strcmp(log.Text, "Volume;Volume;Theme;Volume;") == 0,
          "setters raise Changed only on a real change");

    Cart *cart = new Cart();
    cart.Items.Add(new Item("pen", 1.5));
    cart.Items.Add(new Item("book", 12));
    cart.Items[0].Qty = 4;
    cart.Items[1].Price += 3;
    cart.Discount = 0.1;
    check(cart.Count == 2 && cart.Subtotal == 21 && cart.Total > 18.89 && cart.Total < 18.91,
          "computed properties over a list");
    check(strcmp(cart.Items[1].Name, "book") == 0 && cart.Items[1].Qty == 1,
          "get-only property set in the constructor; initializer");

    Thermo th; Baro ba;
    Ref<Sensor> sensors[2];
    sensors[0] = &th; sensors[1] = &ba;
    ba.Pa = 99000;
    String readout = "";
    for (int i = 0; i < 2; i++) readout = readout + f"{sensors[i].Reading}{sensors[i].Unit} ";
    check(strcmp(readout, "21.5C 99kPa ") == 0, "interface properties through Ref<I>");

    Employee *staff[2];
    staff[0] = new Employee(); staff[0].Name = "ann";
    Manager *m = new Manager(); m.Name = "bob"; m.Reports = 3;
    staff[1] = m;
    check(strcmp(staff[0].Badge, "ann:1000") == 0 && strcmp(staff[1].Badge, "bob:1300") == 0,
          "virtual property overridden in a subclass");
    m.Reports++;
    check(staff[1].Pay == 1400, "++ on a property, read through the base type");

    Order *o1 = new Order(); Batch *b1 = new Batch(); Order o2;
    check(o1.Id == 1 && b1.Id == 2 && o2.Id == 3 && serial == 3, "each initializer runs once per object");
    check(strcmp(b1.State, "new!") == 0 && b1.Size == 10, "base initializers, then the constructor body");

    long acc = 0;
    Item *it = new Item("x", 2);
    for (int i = 0; i < 100000; i++) { it.Qty = i % 7; acc += (long) it.Total; }
    check(acc == 2 * (100000 / 7 * 21 + 0 + 1 + 2 + 3 + 4), "100k property updates in a loop");

    delete s; delete cart; delete staff[0]; delete m; delete o1; delete b1; delete it;
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
