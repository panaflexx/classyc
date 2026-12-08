/* val-065-events.cy — OOP stage 4c: Event<void(A...)>.
 *
 * An Event holds handlers: any value that converts to Func<void(A...)>
 * (functions, lambdas, closures, bound methods).
 *   ev += h      add (an empty Func is ignored)
 *   ev -= h      remove the last handler with the same function and the same
 *                captured values (bound methods: the same object)
 *   ev(args)     call every handler in order; same as ev.Fire(args)
 *   ev.Count()   ev.Clear()
 * The Event owns private copies of its handlers' closures: a handler made in
 * a function that has returned still works.  Adding or removing handlers
 * while the Event fires takes effect from the next Fire.  Events can't be
 * copied or passed by value.
 *
 * Covers: an observable model with views, a price feed with filtered
 * subscribers that unsubscribe themselves, an event-driven state machine,
 * handler ownership, and long loops of += / Fire / -= (bounded stack: these
 * pass class values by value, which used to grow the stack per iteration).
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-065-events.cy -eg
 */
#include <stdio.h>
#include <string.h>

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

/* ---- observable model + views ------------------------------------------ */
class Model {
    String Name;
    int Value;
    Event<void(String, int)> Changed;
    void Set(int v) { if (v == Value) return; Value = v; Changed(Name, v); }
};

class View {
    String Log;
    int Renders;
    void Render(String name, int v) { Renders++; Log = Log + name + "=" + v + ";"; }
};

/* ---- price feed: subscribers with thresholds --------------------------- */
class Feed {
    Event<void(int)> Tick;
    void Publish(int price) { Tick(price); }
};

class Alert {
    String Who;
    int Fired;
    Feed *Source;
    int Limit;
    void OnTick(int price) {
        if (price < Limit) return;
        Fired++;
        Source.Tick -= OnTick;                 /* one-shot: unsubscribe itself (this.OnTick) */
    }
};

/* Text built up by handlers: a class field owns its String (a String
   written through a plain String* would be freed with the handler's scope). */
class Journal { String Text; };

/* handlers made in a function that returns before they run */
void subscribe_logger(Feed *f, Journal *out, String prefix) {
    String sep = ",";
    f.Tick += p => out.Text = out.Text + prefix + p + sep;
}

/* ---- state machine driven by events ------------------------------------ */
class Door {
    String State;
    Event<void(String, String)> Transition;   /* from, to */
    Door() { State = "closed"; }
    void Go(String to) {
        String from = State + "";      /* a copy: State = to frees the old buffer */
        State = to;
        Transition(from, to);
    }
};

/* ---- helpers for the loop checks --------------------------------------- */
int acc = 0;
void bump(int x) { acc += x; }
Func<void(int)> adder(int k) { return x => acc += x * k; }

int main() {
    printf("=== val-065: events ===\n");

    /* 1. model / views */
    Model *m = new Model();
    m.Name = "temp";
    View *v1 = new View(), *v2 = new View();
    m.Changed += v1.Render;
    m.Changed += v2.Render;
    m.Set(20);
    m.Set(20);
    m.Set(25);
    check(v1.Renders == 2 && strcmp(v1.Log, "temp=20;temp=25;") == 0,
          "bound-method handlers see each change once");
    m.Changed -= v1.Render;
    m.Set(30);
    check(v1.Renders == 2 && v2.Renders == 3, "-= a bound method stops only that view");
    delete m; delete v1; delete v2;

    /* 2. feed with one-shot alerts and loggers */
    Feed *feed = new Feed();
    Alert *hi = new Alert(), *lo = new Alert();
    hi.Who = "hi"; hi.Limit = 150; hi.Source = feed;
    lo.Who = "lo"; lo.Limit = 100; lo.Source = feed;
    feed.Tick += hi.OnTick;
    feed.Tick += lo.OnTick;
    Journal *log = new Journal();
    subscribe_logger(feed, log, "p");
    check(feed.Tick.Count() == 3, "three subscribers");
    feed.Publish(90);
    feed.Publish(120);
    check(lo.Fired == 1 && hi.Fired == 0 && feed.Tick.Count() == 2,
          "a handler that unsubscribes itself while firing");
    feed.Publish(200);
    feed.Publish(300);
    check(hi.Fired == 1 && lo.Fired == 1 && feed.Tick.Count() == 1, "both one-shots done");
    check(strcmp(log.Text, "p90,p120,p200,p300,") == 0,
          "a closure from a returned function keeps its String captures");
    delete feed; delete hi; delete lo; delete log;

    /* 3. state machine */
    Door *d = new Door();
    Journal *trail = new Journal();
    int opens = 0;
    int *op = &opens;
    d.Transition += (from, to) => trail.Text = trail.Text + from + ">" + to + " ";
    d.Transition += (from, to) => { if (strcmp(to, "open") == 0) (*op)++; };
    d.Go("open"); d.Go("closed"); d.Go("open"); d.Go("locked");
    check(strcmp(trail.Text, "closed>open open>closed closed>open open>locked ") == 0 && opens == 2,
          "transitions reach every handler, in order");
    delete d; delete trail;

    /* 4. -= matching */
    Event<void(int)> ev;
    ev += adder(1); ev += adder(2); ev += adder(1); ev += bump;
    check(ev.Remove(adder(3)) == 0 && ev.Count() == 4, "different captures: no match");
    ev -= adder(1);
    acc = 0;
    ev(1);
    check(ev.Count() == 3 && acc == 1 + 2 + 1, "same function, same captures: one removed");
    Func<void(int)> none;
    ev += none;
    check(ev.Count() == 3, "adding an empty Func is ignored");

    /* 5. long loops: bounded memory and stack */
    acc = 0;
    for (int i = 0; i < 1000000; i++) {
        Event<void(int)> tmp;
        tmp += bump;
        tmp += adder(2);
        tmp(1);
        tmp -= bump;
    }
    check(acc == 3000000, "a million short-lived Events");
    Event<void(int)> churn;
    for (int i = 0; i < 1000000; i++) { churn += adder(i & 7); churn -= adder(i & 7); }
    check(churn.Count() == 0, "a million += / -= pairs");

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
