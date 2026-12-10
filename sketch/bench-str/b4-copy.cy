/* Class values with String fields copied in a loop. */
#include "bench.h"
class Person { String First; String Last; String City; int Age; };
Person make(int i) { Person p; p.First = f"first{i}"; p.Last = "last"; p.City = "somewhere-long-city-name"; p.Age = i; return p; }
int main() {
    double t0 = now_ms(); long n = 0;
    Person base = make(1);
    for (int i = 0; i < 1000000; i++) {
        Person q = base;
        Person r = q;
        r.Age = i;
        n += r.Age + (long) q.City.length();
    }
    report("b4 class value copies", now_ms() - t0, n);
    return 0;
}
