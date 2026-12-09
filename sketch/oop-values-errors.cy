/* oop-values-errors.cy -- move-only class values (rule 2) can't be copied.
 *
 * A class with a destructor, a List / Map / Set, or an Event (or a class
 * with a field like that) is move-only: copying it needs `move x`.
 *
 * Run: ./bin/classyc -I include sketch/oop-values-errors.cy -eg
 * Expect: 5 errors, on lines 23, 24, 26, 27 and 30; nothing else
 */
#include "list.h"

class Handle { int Fd; ~Handle() { } };
class Device { Handle Port; String Name; };
class Log { List<int> Lines; };

Device keep;
Device give(Device d) { return d; }
Device ok(Device d) { Device x = move d; return x; }

int main() {
    Handle h;
    Device d;
    Log l;
    Handle h2 = h;
    Device d2 = d;
    Device d3 = move d;
    keep = d3;
    Log l2 = l;
    Log l3 = move l;
    keep = give(move d3);
    give(keep);
    return 0;
}
