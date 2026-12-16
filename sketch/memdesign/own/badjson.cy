#include <stdio.h>
int main() { dict p = json("{\"a\": [1, {bad"); defer delete p; printf("p=%p\n", (void *) p); return 0; }
