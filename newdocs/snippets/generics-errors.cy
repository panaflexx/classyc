/* Constraint failures are one error at the use (this file doesn't compile). */
// EXIT: 1
class Animal { virtual String Sound() { return "..."; } };
class Rock { int Mass; };
class Cage<T : Animal> { T *Inside; };
interface Sized { int Size(); }
int Measure<T : Sized>(T *x) { return x.Size(); }
int main() {
    Cage<Rock> c;
    Rock r;
    Measure(&r);
    return 0;
}
