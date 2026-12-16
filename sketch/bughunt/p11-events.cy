#include <stdio.h>
#include "list.h"
#include "map.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class Btn { Event<void(int)> Click; Event<void(String)> Named; void Fire(int n) { Click(n); } };
class Sink { int Got; String Last; void On(int v) { Got += v; } void OnName(String s) { Last = s; } };
int total = 0;
void bump(int v) { total += v; }
int main() {
    Btn b; Sink s; s.Got = 0;
    b.Click += s.On;
    b.Click += bump;
    b.Fire(3);
    check(s.Got == 3 && total == 3, "two handlers fire");
    b.Click -= bump;
    b.Fire(2);
    check(s.Got == 5 && total == 3, "unsubscribe named function");
    b.Click -= s.On;
    check(b.Click.Count() == 0, "unsubscribe bound method");
    b.Fire(9);
    check(s.Got == 5, "empty event fire is a no-op");
    int *pt = &total;
    for (int i = 0; i < 5; i++) b.Click += (int v) => { *pt += v; };
    b.Fire(1);
    check(total == 8 && b.Click.Count() == 5, f"five lambdas ({total})");
    b.Named += s.OnName;
    String msg = "hello";
    b.Named(msg + "!");
    check(s.Last == "hello!", "event with String arg stored in field");
    Btn c = move b;
    c.Fire(1);
    check(total == 13, "moved event keeps handlers");
    Func<int(int)> sq = (int x) => x * x;
    Func<int(int)> sq2 = sq;
    sq = (int x) => x + 1;
    check(sq2(3) == 9 && sq(3) == 4, "Func copy independent of reassign");
    Func<String(String)> up = (String x) => x + x;
    auto fl = List<Func<String(String)>>();
    fl.Add(up); fl.Add(up);
    String r = "a";
    for (Func<String(String)> f in fl) r = f(r);
    check(r == "aaaa", "List of String funcs");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
