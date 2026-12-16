#include <stdio.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
class Log {
    static String Last;
    static int Lines = 0, Errors;
    static Log *Inst;
    static void Write(String s) { Last = s; Lines++; }
    String Show() { return f"{Lines}:{Last}"; }
};
class Base { static int Count; Base() { Count++; } };
class Derived : Base { int Total() { return Count; } };
class Box<T> { static int Made; T V; Box(T v) { V = v; Made++; } };
class Calc { static int K = 10; int Apply(int a) { Func<int(int)> f = (int x) => x + K; return f(a); } };
int main() {
    for (int i = 0; i < 100; i++) Log.Write(f"line {i}");
    Log l;
    check(Log.Lines == 100 && Log.Last == "line 99", "String static field written in a loop");
    check(l.Show() == "100:line 99", "read from an instance method");
    check(l.Lines == 100, "obj.F reads the static");
    Log.Errors += 2; Log.Errors++;
    check(Log.Errors == 3, "compound assignment");
    Log.Inst = &l;
    check(Log.Inst->Show() == "100:line 99", "pointer to own class");
    Derived d1, d2;
    check(d2.Total() == 2 && Base.Count == 2 && Derived.Count == 2, "inherited static");
    Box<int> a = Box<int>(1), b = Box<int>(2); Box<String> c = Box<String>("x");
    check(Box<int>.Made == 2 && Box<String>.Made == 1, "one per generic specialization");
    Calc k;
    check(k.Apply(1) == 11, "in a Func lambda");
    int *p = &Log.Lines;
    check(*p == 100, "address of a static field");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
