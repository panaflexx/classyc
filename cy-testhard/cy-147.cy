/* Test 147: is / as across siblings and nulls */
#include <stdio.h>
interface Named { String GetName(); }
class Animal { virtual String Kind() { return "animal"; } };
class Dog : Animal impl Named { String N; Dog(String n) { N = n; } override String Kind() { return "dog"; } String GetName() { return N; } };
class Cat : Animal { override String Kind() { return "cat"; } };
int main() {
    Animal *zoo[4] = { new Dog("rex"), new Cat(), NULL, new Animal() };
    for (int i = 0; i < 4; i++) {
        Animal *a = zoo[i];
        Dog *d = a as Dog;
        Cat *c = a as Cat;
        printf("%d: dog=%d cat=%d", i, d != NULL, c != NULL);
        if (a is Dog) printf(" name=%s", (a as Dog).GetName());
        printf("\n");
    }
    return 0;
}
