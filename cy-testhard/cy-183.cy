/* Test 183: Dict-bind casts into nested class values, strict and lenient */
#include <stdio.h>
class Addr { String City; int Zip; };
class User { String Name; int Age; Addr Home; };
int main() {
    dict d = { "Name": "ann", "Age": 30, "Home": { "City": "Oslo", "Zip": 150 } };
    User u = (User) d;
    User v = (User) ? { "Name": "bob" };
    User w = u;
    w.Home.City = "Bergen";
    printf("%s %d %s %d | %s %d | %s %s\n", u.Name, u.Age, u.Home.City, u.Home.Zip, v.Name, v.Age, w.Home.City, u.Home.City);
    try {
        User bad = (User) { "Age": 3 };
        printf("no throw %s\n", bad.Name);
    } catch (KeyException e) { printf("key: %s\n", e.Message); }
    for (int i = 0; i < 1000; i++) { User t = (User) d; }
    return 0;
}
