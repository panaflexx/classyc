/* A global String store already takes its own reference.  The for-in view
 * assignment must not add a second, function-local reference as well. */
#include <stdio.h>
#include "list.h"

typedef struct { unsigned int magic, rc; } StringHeader;
String global_best;

List<String> make_values() {
    auto values = List<String>();
    values.Add(f"first{0}");
    values.Add(f"best{1}");
    return move values;
}

int main() {
    auto values = make_values();
    for (String s in values) global_best = s;
    unsigned rc = ((StringHeader *)global_best - 1)->rc;
    printf("global_best=%s rc=%u\n", global_best, rc);
    return global_best == "best1" && rc == 2 ? 0 : 1;
}
