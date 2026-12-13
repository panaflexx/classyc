/* EXPECT compile-fail */
class Base { virtual int K() { return 1; } };
class Der : Base { override int K() { return 2; } };
int main() {
    Der d;
    Base b = d;
    return b.K();
}
