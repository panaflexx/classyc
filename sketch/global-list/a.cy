#include <stdio.h>
#include "list.h"
static List<String> hist;
static String last = "";
int main() {
    for (int i = 0; i < 3; i++) hist.Add(f"entry {i}");
    last = f"last {hist.Count()}";
    printf("%d %s\n", hist.Count(), (const char *) last);
    return 0;
}
