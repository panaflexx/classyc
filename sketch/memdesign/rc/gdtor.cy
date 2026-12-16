#include <stdio.h>
class G { String Name; ~G () { printf ("~G %s\n", (char *) Name); } };
G g1;
G g2;
int main () { g1.Name = f"one{1}"; g2.Name = "two"; printf ("main done\n"); return 0; }
