/* Test 146: Deep virtual hierarchy with base calls at every level */
#include <stdio.h>
class L0 { String Tag; L0() { Tag = "0"; } virtual String Say() { return "L0"; } };
class L1 : L0 { override String Say() { return "L1>" + base.Say(); } };
class L2 : L1 { override String Say() { return "L2>" + base.Say(); } };
class L3 : L2 { override String Say() { return "L3>" + base.Say(); } };
class L4 : L3 { override String Say() { return "L4>" + base.Say(); } };
sealed class L5 : L4 { override String Say() { return "L5>" + base.Say(); } };
int main() {
    L0 *objs[6] = { new L0(), new L1(), new L2(), new L3(), new L4(), new L5() };
    for (int i = 0; i < 6; i++) printf("%s %s\n", objs[i].Say(), objs[i].Tag);
    for (int i = 0; i < 6; i++) delete objs[i];
    return 0;
}
