/* oop-4c-events-errors.cy — EXPECTED TO FAIL compilation (8 errors):
 * a non-void Event, an Event parameter by value, assigning and
 * copy-initializing an Event, a handler of the wrong signature, a lambda of
 * the wrong arity, firing with the wrong arguments, and capturing an Event
 * by value.
 *   ./bin/classyc -I include sketch/oop-4c-events-errors.cy -eg
 */
void hs(char *s) { }
void take(Event<void(int)> e) { }
int main() {
    Event<int(int)> bad;
    Event<void(int)> a, b;
    a = b;
    Event<void(int)> c = a;
    a += hs;
    a += (x, y) => 0;
    a(1, 2);
    Func<int()> g = () => a.Count();
    return 0;
}
