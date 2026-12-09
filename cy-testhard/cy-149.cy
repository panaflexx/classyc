/* Test 149: Properties: computed, auto, read-only, chained through objects */
#include <stdio.h>
class Temp {
    double C;
    double F { get { return C * 9 / 5 + 32; } set { C = (value - 32) * 5 / 9; } }
    int Samples { get; set; } = 3;
    double K => C + 273.15;
};
class Station { Temp *T; String Name { get; set; } };
int main() {
    Station *s = new Station();
    s.T = new Temp();
    s.T.F = 212;
    s.T.Samples += 4;
    s.T.Samples++;
    s.Name = "north";
    s.Name = s.Name + "-1";
    printf("%.1f %.2f %d %s\n", s.T.C, s.T.K, s.T.Samples, s.Name);
    delete s.T;
    delete s;
    return 0;
}
