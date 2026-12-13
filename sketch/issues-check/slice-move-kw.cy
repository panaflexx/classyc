/* EXPECT compile-fail
 * Does `move` make a slice legal?
 */
class Base {
    virtual int K() { return 1; }
    virtual ~Base() { }
};
class Der : Base {
    override int K() { return 2; }
    ~Der() { }
};
int main() {
    Der d;
    Base b = move d;
    return b.K();
}
