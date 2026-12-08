/* val-064-closures.cy — OOP stage 4b: capturing lambdas in Func values.
 *
 * A lambda that uses locals of its function becomes a closure when it is
 * stored in a Func<R(A...)>.  Captures are by value, copied when the lambda
 * is created (assigning to one inside the lambda is a compile error).
 * Strings are copied into the environment; a captured Func's environment is
 * nested; class pointers are copied (the object is shared, not owned);
 * inside a method, `this` is captured (also when a member is named bare).
 *
 * Lifetime follows String rules: a closure lives in the String arena of the
 * function that made it (freed at its return, or per loop iteration),
 * survives being returned, and fields, globals and List / Map elements take
 * a private clone that their owner frees.
 *
 * Covers: realistic uses (callback registry, generators over shared state,
 * configurable formatters, a middleware pipeline, a comparator capturing its
 * direction), the capture rules, every owner kind, and arena bounds
 * (closures made in a loop do not accumulate; stored ones stay valid).
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-064-closures.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"

unsigned long c2m_str_checkpoint(void); /* the String arena's allocation count */

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

typedef Func<int(int)> IntOp;
typedef Func<String(String)> StrOp;
typedef Func<int(int, int)> Cmp;

/* ---- shared state through a captured pointer -------------------------- */
class Tally { int Count; int Sum; };

IntOp recorder(Tally *t, int weight) {
    return x => { t.Count++; t.Sum += x * weight; return t.Sum; };
}

/* ---- configurable formatters ------------------------------------------ */
StrOp formatter(String prefix, String suffix, int upper) {
    return s => upper ? prefix + s.upper() + suffix : prefix + s + suffix;
}

/* ---- middleware: each stage wraps the next ---------------------------- */
StrOp wrap(StrOp next, String tag) {
    return s => "<" + tag + ">" + next(s) + "</" + tag + ">";
}

/* ---- comparator capturing its direction ------------------------------- */
Cmp by_value(int descending) {
    return (a, b) => descending ? b - a : a - b;
}
void sort_ints(int *xs, int n, Cmp cmp) {
    for (int i = 1; i < n; i++)
        for (int j = i; j > 0 && cmp(xs[j - 1], xs[j]) > 0; j--) {
            int tmp = xs[j]; xs[j] = xs[j - 1]; xs[j - 1] = tmp;
        }
}

/* ---- callback registry: handlers own their closures ------------------- */
class Registry {
    Map<String, List<StrOp>*> *Handlers;
    Registry() { Handlers = new Map<String, List<StrOp>*>(); Handlers.ownsValues(); }
    ~Registry() { delete Handlers; }
    void On(String ev, StrOp h) {
        if (!Handlers.ContainsKey(ev)) Handlers[ev] = new List<StrOp>();
        Handlers[ev].Add(h);
    }
    String Emit(String ev, String arg) {
        String out = "";
        if (!Handlers.ContainsKey(ev)) return out;
        for (StrOp h in Handlers[ev]) out = out + h(arg) + ";";
        return out;
    }
};

void register_greeters(Registry *r, String who) {
    String polite = "dear " + who;           /* built here, gone after return */
    r.On("hi", s => "hello " + polite + " from " + s);
    r.On("hi", s => polite.upper());
    r.On("bye", s => "bye " + who);
}

/* ---- methods capture this --------------------------------------------- */
class Account {
    String Owner;
    int Balance;
    IntOp Depositor() { return amt => Balance += amt; }
    Func<String()> Statement() { String head = "acct "; return () => head + Owner + "=" + Balance; }
};

/* ---- owners ----------------------------------------------------------- */
class Job { String Name; IntOp Step; };
Job *make_job(String name, int factor) {
    String label = name + "-job";
    Job *j = new Job();
    j.Name = label;
    j.Step = x => x * factor + (int) label.length();
    return j;
}
IntOp current;
void install(int k) { String note = "k="; note = note + k; current = x => x + k + (int) note.length(); }

int main() {
    printf("=== val-064: closures ===\n");

    /* 1. capture rules */
    int base = 10;
    IntOp f = x => x + base;
    base = 1000;
    check(f(1) == 11, "captures are copies taken when the lambda is created");
    String name = "ann";
    StrOp hello = s => s + " " + name;
    name = "bob";
    check(strcmp(hello("hi"), "hi ann") == 0, "a captured String is copied too");
    Tally *t = new Tally();
    IntOp rec = recorder(t, 2);
    rec(1); rec(5);
    check(t.Count == 2 && t.Sum == 12, "a captured pointer shares its object");

    /* 2. formatters and middleware */
    StrOp shout = formatter("[", "]", 1), plain = formatter("(", ")", 0);
    check(strcmp(shout("go"), "[GO]") == 0 && strcmp(plain("go"), "(go)") == 0,
          "two closures from one factory keep separate captures");
    StrOp page = wrap(wrap(plain, "b"), "p");
    check(strcmp(page("x"), "<p><b>(x)</b></p>") == 0, "closures wrapping closures");

    /* 3. comparator */
    int xs[5] = {3, 1, 4, 1, 5};
    sort_ints(xs, 5, by_value(1));
    check(xs[0] == 5 && xs[4] == 1, "comparator captures its direction (descending)");
    sort_ints(xs, 5, by_value(0));
    check(xs[0] == 1 && xs[4] == 5, "comparator captures its direction (ascending)");

    /* 4. registry: closures from a finished function, inside List in Map */
    Registry *reg = new Registry();
    register_greeters(reg, "cy");
    check(strcmp(reg.Emit("hi", "me"), "hello dear cy from me;DEAR CY;") == 0,
          "registered closures outlive the function that made them");
    check(strcmp(reg.Emit("bye", ""), "bye cy;") == 0 && strcmp(reg.Emit("none", ""), "") == 0,
          "registry dispatch");

    /* 5. methods */
    Account *acct = new Account();
    acct.Owner = "zed";
    IntOp dep = acct.Depositor();
    dep(30); dep(12);
    check(acct.Balance == 42, "a method's closure updates this");
    check(strcmp(acct.Statement()(), "acct zed=42") == 0, "a method's closure reads this");

    /* 6. owners */
    Job *j = make_job("build", 3);
    check(j.Step(2) == 6 + 9 && strcmp(j.Name, "build-job") == 0,
          "field closure capturing a String of a finished function");
    install(5);
    IntOp keep = current;
    check(current(0) == 5 + 3, "global closure");
    Job *k = new Job();
    k.Step = current;
    install(7);
    check(k.Step(0) == 8 && current(0) == 10, "copying a global into a field takes a clone");
    k.Step = j.Step;
    delete j;
    check(k.Step(1) == 3 + 9, "a field clone survives its source's owner");

    /* 7. arena bounds */
    unsigned long mark = c2m_str_checkpoint();
    int total = 0;
    for (int i = 0; i < 2000; i++) {
        String tag = "#";
        IntOp tmp = x => x + i + (int) tag.length();
        total += tmp(0);
    }
    check(total == 1999000 + 2000 && c2m_str_checkpoint() == mark,
          "closures made per iteration are released per iteration");
    auto kept = List<IntOp>();
    for (int i = 0; i < 100; i++) kept.Add(x => x + i);
    int ksum = 0;
    for (IntOp op in kept) ksum += op(0);
    check(ksum == 4950, "closures stored from a loop stay valid");

    delete t; delete reg; delete acct; delete k;
    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
