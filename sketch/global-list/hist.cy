#include <stdio.h>
#include "list.h"
static List<String> hist;
static String last = "";
void remember(int i) {
    hist.Add(f"entry {i}");
    last = f"last {i}";
}
int remembered() { return hist.Count(); }
