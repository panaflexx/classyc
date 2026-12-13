/* EXPECT run */
#include <stdio.h>
int main() {
    try { throw new RuntimeException("x"); }
    catch (Exception e) { printf("%s\n", e.Message); }
    return 0;
}
