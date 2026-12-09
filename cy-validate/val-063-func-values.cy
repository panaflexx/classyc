/* val-063-func-values.cy — OOP stage 4a: storable function values,
 * Func<R(A...)>.
 *
 * A Func is a small value { fn, target, env }, one class per signature.  It
 * converts from named functions, function pointers, non-capturing lambdas
 * (untyped ones take their parameter types from the Func), bound methods
 * (obj.M / p->M; virtual methods dispatch) and 0.  None of these allocate.
 * Calls are f (x) or f.Invoke (x); an empty Func compares equal to 0 and
 * calling it throws NullException.
 *
 * Covers: every conversion source in initializers, assignments, arguments,
 * returns, casts and ?:; Funcs as fields, globals, array / List / Map
 * elements; copying a Func; Func-returning Funcs; String and void
 * signatures; strategy / callback-registry / pipeline patterns.
 *
 * Run: ./bin/classyc -g -I include cy-validate/val-063-func-values.cy -eg
 */
#include <stdio.h>
#include <string.h>
#include "list.h"
#include "map.h"

int passed = 0, failed = 0;
void check(int cond, const char *label) {
    if (cond) { printf("  PASS  %s\n", label); passed++; }
    else      { printf("  FAIL  %s\n", label); failed++; }
}

typedef Func<int(int)> IntOp;
typedef Func<int(int, int)> BinOp;

int add1(int x) { return x + 1; }
int neg(int x) { return -x; }
int plus(int a, int b) { return a + b; }
int times(int a, int b) { return a * b; }
int answer() { return 42; }
String shout(String s) { return s + "!"; }

/* ---- bound methods ---------------------------------------------------- */
class Account {
    int Balance;
    Account(int b) { Balance = b; }
    int Deposit(int n) { Balance += n; return Balance; }
    int Get() { return Balance; }
};

class Shape {
    virtual int Sides() { return 0; }
    int Twice(int k) { return 2 * k; }
};
class Tri : Shape { override int Sides() { return 3; } };
class Sq : Shape { override int Sides() { return 4; } };

/* ---- strategy: a Func field chosen at run time ------------------------- */
class Calculator {
    BinOp Op;
    String Name;
    Calculator(String name, BinOp op) { Name = name; Op = op; }
    int Run(int a, int b) { return Op(a, b); }
};

/* ---- callback registry ------------------------------------------------- */
/* Handlers record into a class field: fields own their Strings (a global
   String would dangle, SHORTCOMINGS.md #10). */
class Log { int Events; String Last; };
Log *log = 0;
void on_save(String what) { log.Events++; log.Last = "saved " + what; }
void on_load(String what) { log.Events += 10; log.Last = "loaded " + what; }

class Bus {
    Map<String, Func<void(String)>> Handlers;
    Bus() { Handlers = Map<String, Func<void(String)>>(); }
    void On(String name, Func<void(String)> h) { Handlers[name] = h; }
    int Emit(String name, String arg) {
        if (!Handlers.ContainsKey(name)) return 0;
        Handlers[name](arg);
        return 1;
    }
};

/* ---- higher-order helpers ---------------------------------------------- */
int apply(IntOp f, int v) { return f(v); }
int apply_n(IntOp f, int n, int v) { for (int i = 0; i < n; i++) v = f(v); return v; }
int fold(List<int> *xs, BinOp f, int seed) { int acc = seed; for (int x in xs) acc = f(acc, x); return acc; }
IntOp choose(int which) {
    if (which == 0) return add1;
    if (which == 1) return x => x * 10;
    return 0;
}
Func<IntOp(int)> chooser() { return choose; }

IntOp global_hook;

int main() {
    printf("=== val-063: Func values ===\n");

    /* 1. conversion sources */
    IntOp f = add1;
    check(f(1) == 2 && f.Invoke(1) == 2, "named function; f(x) and f.Invoke(x)");
    f = (int x) => x * x;
    check(f(7) == 49, "typed lambda");
    f = x => x - 3;
    check(f(10) == 7, "untyped lambda gets int from Func<int(int)>");
    int (*fp)(int) = neg;
    f = fp;
    check(f(5) == -5, "C function pointer");
    check(apply(neg, 4) == -4 && apply(x => x + 100, 1) == 101, "function and lambda as arguments");

    /* 2. signatures */
    Func<int()> k = answer;
    BinOp p = plus;
    Func<String(String)> s = shout;
    log = new Log();
    Func<void(String)> v = on_save;
    v("doc");
    check(k() == 42 && p(2, 3) == 5 && strcmp(s("hey"), "hey!") == 0 && log.Events == 1,
          "zero / two parameters, String and void");

    /* 3. copying: a Func is a value */
    IntOp a = add1;
    IntOp b = a;
    a = neg;
    check(b(1) == 2 && a(1) == -1, "assignment copies; later changes don't alias");

    /* 4. bound methods */
    Account *acct = new Account(100);
    IntOp dep = acct.Deposit;
    dep(5);
    dep(10);
    Func<int()> bal = acct.Get;
    check(acct.Balance == 115 && bal() == 115, "bound method sees and updates its object");
    Account local = Account(1);
    IntOp ldep = local.Deposit;
    ldep(1);
    check(local.Balance == 2, "method bound to a value object");
    Shape *shapes[2];
    shapes[0] = new Tri();
    shapes[1] = new Sq();
    int sides = 0;
    for (int i = 0; i < 2; i++) {
        Func<int()> sf = shapes[i].Sides;
        sides += sf();
    }
    check(sides == 7, "bound virtual method dispatches on the dynamic type");
    IntOp tw = shapes[0]->Twice;
    check(tw(21) == 42, "p->M binding");

    /* 5. empty Funcs */
    IntOp none;
    IntOp zero = 0;
    check(none == 0 && zero == 0 && 0 == none && f != 0, "default and = 0 are empty");
    int caught = 0;
    try { none(1); } catch (NullException e) { caught = 1; }
    check(caught, "calling an empty Func throws NullException");
    check(choose(2) == 0 && choose(0) != 0, "returning 0 gives an empty Func");

    /* 6. strategy pattern */
    Calculator *add = new Calculator("add", plus);
    Calculator *mul = new Calculator("mul", times);
    Calculator *mx = new Calculator("max", (a, b) => a > b ? a : b);
    check(add.Run(3, 4) == 7 && mul.Run(3, 4) == 12 && mx.Run(3, 4) == 4, "Func field as strategy");
    mul.Op = plus;
    check(mul.Run(3, 4) == 7, "strategy swapped at run time");

    /* 7. callback registry in a Map */
    Bus *bus = new Bus();
    bus.On("save", on_save);
    bus.On("load", on_load);
    log.Events = 0;
    bus.Emit("save", "a.txt");
    bus.Emit("load", "b.txt");
    int missing = bus.Emit("quit", "");
    check(log.Events == 11 && strcmp(log.Last, "loaded b.txt") == 0 && missing == 0,
          "Map<String, Func> dispatch table");

    /* 8. pipeline in a List */
    auto pipeline = List<IntOp>();
    pipeline.Add(add1);
    pipeline.Add(x => x * 2);
    pipeline.Add(neg);
    int val = 4;
    for (IntOp step in pipeline) val = step(val);
    check(val == -10 && pipeline.Count() == 3, "List<Func> pipeline");

    /* 9. arrays of Funcs, folds */
    BinOp ops[2];
    ops[0] = plus;
    ops[1] = times;
    auto xs = List<int>();
    xs.Add(1); xs.Add(2); xs.Add(3); xs.Add(4);
    check(fold(&xs, ops[0], 0) == 10 && fold(&xs, ops[1], 1) == 24, "Func array elements; fold");
    check(apply_n(x => x * 2, 10, 1) == 1024, "a Func applied repeatedly");

    /* 10. Funcs of Funcs, casts, ?: */
    Func<IntOp(int)> pick = chooser();
    check(pick(0)(5) == 6 && pick(1)(5) == 50, "Func returning a Func");
    int flag = 1;
    IntOp c = flag ? (IntOp) add1 : (IntOp) neg;
    check(c(1) == 2, "casts and ?:");
    Account bm = Account(3);
    Func<int()> which = flag ? bm.Get : (() => 9);
    Func<int()> other = flag ? (() => 9) : bm.Get;
    check(which() == 3 && other() == 9, "?: between a bound method and a lambda");

    /* 11. global Func */
    check(global_hook == 0, "global Func starts empty");
    global_hook = x => x + 7;
    check(apply(global_hook, 1) == 8, "global Func set and passed on");

    delete acct;
    delete shapes[0];
    delete shapes[1];
    delete add; delete mul; delete mx;
    delete bus;
    delete log;

    printf("\n=== %d passed, %d failed ===\n", passed, failed);
    return failed;
}
