/* bugs/056: globals that live in a file without main. */
#include <stdio.h>
#include "list.h"
#include "map.h"

static List<String> entries;           /* a file-scope global collection */
Map<String, int> tally;                /* exported, too */

void note(String s) {
    entries.Add(s);
    tally.Set(s, tally.GetOr(s, 0) + 1);
}

int noted() { return entries.Count(); }

/* a static local collection */
int seen(String s) {
    static List<String> once;
    if (once.Contains(s)) return 1;
    once.Add(f"{s}!");
    once.Add(s);
    return 0;
}
