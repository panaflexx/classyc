/* oop-4c-events.cy — OOP 4c: Event<void(A...)>.
 * An Event is a list of handlers (any Func<void(A...)> value: functions,
 * lambdas, closures, bound methods).  ev += h adds, ev -= h removes the last
 * handler with the same function and the same captured values, ev(args) or
 * ev.Fire(args) calls them in order, plus Count() and Clear().  The Event
 * owns copies of its handlers' closures; += / -= while firing take effect
 * from the next Fire.  Events can't be copied (pass a pointer).
 * Expect ALL PASSED in -eg / -ei / -el and AOT.
 *   ./bin/classyc -I include sketch/oop-4c-events.cy -eg
 */
#include <stdio.h>
#include <string.h>

int fails = 0;
void check(int ok, const char *m) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", m); if (!ok) fails++; }

int total = 0;
void add_it(int x) { total += x; }
void add_ten(int x) { total += 10 * x; }
Func<void(int)> scaled(int k) { String tag = "k"; return x => total += x * k + (int) tag.length() - 1; }

class Meter {
    int Sum;
    void Take(int x) { Sum += x; }
};

class Button {
    String Label;
    Event<void(String)> Clicked;
    void Click() { Clicked(Label); }
};

Event<void(int)> *busy_ev;
void unsubscribe_self(int x) { total += 100; *busy_ev -= unsubscribe_self; *busy_ev += add_it; }

int main() {
    Event<void(int)> ev;
    check(ev.Count() == 0, "a new Event is empty");
    ev(1);
    check(total == 0, "firing an empty Event does nothing");

    /* += and calling */
    ev += add_it;
    ev += add_ten;
    ev(2);
    check(total == 22 && ev.Count() == 2, "functions, called in order");
    ev.Fire(1);
    check(total == 33, "Fire is the same as calling");

    /* -= matches the function */
    ev -= add_it;
    total = 0;
    ev(1);
    check(total == 10 && ev.Count() == 1, "-= a function");
    check(ev.Remove(add_it) == 0, "removing an absent handler does nothing");

    /* closures: -= matches function and captured values */
    ev.Clear();
    ev += scaled(2);
    ev += scaled(3);
    ev += scaled(2);
    total = 0;
    ev(1);
    check(total == 7 && ev.Count() == 3, "closures, each with its own captures");
    ev -= scaled(2);
    total = 0;
    ev(1);
    check(total == 5 && ev.Count() == 2, "-= removes one handler with the same captures");
    ev -= scaled(4);
    check(ev.Count() == 2, "-= with different captures removes nothing");
    int k = 1000;
    ev += x => total += x * k;
    total = 0;
    ev(1);
    check(total == 1005, "an inline capturing lambda");

    /* bound methods: same object */
    Meter *m1 = new Meter(), *m2 = new Meter();
    Event<void(int)> me;
    me += m1.Take;
    me += m2.Take;
    me(5);
    me -= m1.Take;
    me(1);
    check(m1.Sum == 5 && m2.Sum == 6, "bound methods; -= matches the object");

    /* changing an Event while it fires */
    Event<void(int)> se;
    busy_ev = &se;
    se += unsubscribe_self;
    se += add_ten;
    total = 0;
    se(1);
    check(total == 110 && se.Count() == 2, "changes while firing apply from the next Fire");
    total = 0;
    se(1);
    check(total == 11, "the next Fire sees them");

    /* Event fields */
    Button *b = new Button();
    b.Label = "ok";
    b.Clicked += s => printf("    clicked %s\n", (char *) s);
    String who = "watcher";
    b.Clicked += s => printf("    %s saw %s\n", (char *) who, (char *) s);
    b.Click();
    check(b.Clicked.Count() == 2, "an Event field");
    b.Clicked.Clear();
    check(b.Clicked.Count() == 0, "Clear");
    delete b;

    /* many handlers (the block grows) */
    Event<void(int)> big;
    for (int i = 0; i < 100; i++) big += x => total += x + i;
    total = 0;
    big(0);
    check(total == 4950 && big.Count() == 100, "100 closure handlers");
    for (int i = 0; i < 100; i += 2) big -= x => total += x + i;
    check(big.Count() == 100, "a lambda written elsewhere is a different function");

    delete m1; delete m2;
    printf(fails == 0 ? "ALL PASSED\n" : "%d FAILED\n", fails);
    return fails != 0;
}
