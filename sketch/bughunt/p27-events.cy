#include <stdio.h>
#include "list.h"
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }
String log = "";
class Counter { int N; Event<void(int)> Changed; void Inc() { N++; Changed(N); } };
class Logger { String Tag; void Write(int n) { log += f"{Tag}{n} "; } };
void printer(int n) { log += f"p{n} "; }
Func<void(int)> tagger(String t) { return (int n) => { log += f"{t}{n} "; }; }
int main() {
    Counter c; Logger lg; lg.Tag = "L";
    c.Changed += printer; c.Changed += lg.Write; c.Changed += tagger("x"); c.Changed += tagger("y");
    c.Inc();
    check(log == "p1 L1 x1 y1 ", f"fire order: {log}");
    c.Changed -= tagger("x");
    log = ""; c.Inc();
    check(log == "p2 L2 y2 ", f"-= closure with same captures: {log}");
    c.Changed -= printer; c.Changed -= printer;
    log = ""; c.Inc();
    check(log == "L3 y3 " && c.Changed.Count() == 2, f"-= absent is harmless: {log}");
    for (int i = 0; i < 200; i++) { c.Changed += tagger(f"t{i}"); c.Changed -= tagger(f"t{i}"); }
    log = ""; c.Inc();
    check(log == "L4 y4 ", f"add/remove churn: {log}");
    Func<int(int)> sq = (int x) => x * x;
    List<Func<int(int)>> fs = List<Func<int(int)>>();
    for (int k = 1; k <= 3; k++) fs.Add((int x) => x + k);
    int sum = 0; for (Func<int(int)> f in fs) sum += f(10);
    check(sum == 36 && sq(5) == 25, f"list of closures: {sum}");
    Func<int(int)> g = fs[1];
    fs.Clear();
    check(g(1) == 3, "closure copied out survives Clear");
    c.Changed.Clear();
    log = ""; c.Inc();
    check(log == "", "Clear");
    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
