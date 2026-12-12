/* Inheritance mistakes the compiler rejects (this file doesn't compile). */
// EXIT: 1
class Shape { abstract double Area(); virtual String Kind() { return "shape"; } };
class Square : Shape {
    override double Area() { return 1; }
    sealed override String Kind() { return "square"; }
};
class Tiny : Square { override String Kind() { return "tiny"; } };   /* Kind is sealed */
class Blob : Shape { String Kind() { return "blob"; } };              /* hides a virtual */
int main() {
    Shape *s = new Shape();                                           /* abstract */
    return 0;
}
