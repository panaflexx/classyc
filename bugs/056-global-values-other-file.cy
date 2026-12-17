/* CY-FLAGS: -I bugs/056-support bugs/056-support/journal.cy
 * bugs/056: a global collection in a file without main was never freed.
 * Only the file with main registered the destructor of its global class
 * values with atexit (and defined it right after main, so a global declared
 * after main was missed too).  Strings kept in a global List in another file
 * stayed alive at exit.  Found by the dungeon's chat history in chat.cy.
 * Now every function that uses such a global registers its file's
 * destructor once, and the destructor is defined at the end of the file.
 * The memory check the runner turns on is the assertion. */
#include <stdio.h>
#include "list.h"

void note(String s);
int noted();
int seen(String s);

static void more();

int main() {
    for (int i = 0; i < 3; i++) note(f"entry {i}");
    note("entry 1");
    int dup = seen("a") + seen("b") + seen("a");
    more();
    printf("%d noted, %d seen twice\n", noted(), dup);
    return noted() == 4 && dup == 1 ? 0 : 1;
}

/* a global declared after main, in main's own file */
static List<String> late;

static void more() {
    late.Add(f"late {noted()}");
    late.Add("late literal");
}
