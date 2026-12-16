/* val-098-closure-env-rc.cy — a closure holds a reference to each dict it
 * captures, for as long as the closure (or a copy of it) lives:
 *   the capture survives the original variable's reassignment; copies,
 *   nested closures and Event handlers each keep it alive; the tree is
 *   released when the last holder goes.  The runner's CY_MEM_STATS=check
 *   fails the test if any captured tree is still alive at exit.
 */
#include <stdio.h>
#include <stdlib.h>
int passed = 0, failed = 0;
void check(int ok, const char *what) { printf("  %s  %s\n", ok ? "PASS" : "FAIL", what); if (ok) passed++; else failed++; }

class Bus {
    Event<void(int)> Ping;
    void Fire(int n) { Ping(n); }
};

int seen = 0;

Func<int()> reader(dict d) { return () => (int) d["n"]; }

typedef Func<int()> Reader;
Func<Reader()> nested(dict d) {
    return () => (() => (int) d["n"] + 1);
}

int main() {
    {
        dict d = json("{\"n\": 7}");
        Func<int()> f = reader(d);
        d = json("{\"n\": 1}");
        check(f() == 7, "the capture survives reassigning the variable");
        {
            Func<int()> g = f;
            check(g() == 7, "a copy of the closure reads it too");
        }
        check(f() == 7, "dropping the copy keeps the original's reference");
    }

    {
        dict d = json("{\"n\": 41}");
        Func<Reader()> mk = nested(d);
        d = null;
        Func<int()> inner = mk();
        check(inner() == 42, "a nested closure reads the outer capture");
    }

    {
        Bus bus;
        {
            dict cfg = json("{\"k\": 3}");
            bus.Ping += (int n) => { seen += n * (int) cfg["k"]; };
        }
        bus.Fire(2);
        check(seen == 6, "an Event handler keeps its captured dict alive");
        bus.Ping.Clear();
        dict other = json("{\"k\": 5}");
        Func<void(int)> h = (int n) => { seen += n * (int) other["k"]; };
        bus.Ping += h;
        bus.Ping += h;
        bus.Ping -= h;
        bus.Fire(1);
        check(seen == 11, "-= removes one copy; the other still fires");
    }

    printf("\n%d passed, %d failed\n", passed, failed);
    return failed;
}
