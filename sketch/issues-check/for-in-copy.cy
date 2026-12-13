/* EXPECT run
 * for-in over class values assigns to a copy.
 */
#include <stdio.h>
#include "list.h"

class Person {
    int Age;
    Person(int a) { Age = a; }
};

int main() {
    auto people = List<Person>();
    people.Add(Person(1));
    for (Person p in people) p.Age++;
    printf("age=%d\n", people[0].Age);
    return people[0].Age == 1 ? 0 : 1;
}
