/* bugs/019-safe-nav-reevaluates.cy
 *
 * `?.` duplicates its receiver expression into the null guard, once per `?.`
 * in the chain: pick(s)?.Eng?.Power calls pick() three times.  A receiver
 * with side effects runs them repeatedly (val-035 documents "twice").
 *
 * Expected output: pick called 1 time(s).   Found 2026-12-11.
 * Fixed 2026-12-11 (src/parser.c: a receiver other than a variable or
 * member chain is evaluated once into a temporary, ({ auto __snN = recv; ... })).
 */
#include <stdio.h>

class Engine { int Power; };
class Ship { Engine *Eng; };

int calls = 0;
Ship *pick(Ship *s) { calls++; return s; }

int main() {
    Engine e; e.Power = 7;
    Ship s; s.Eng = &e;
    int p = pick(&s)?.Eng?.Power;
    printf("power %d, pick called %d time(s) (want 1)\n", p, calls);
    return calls == 1 ? 0 : 1;
}
