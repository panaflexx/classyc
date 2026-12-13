/* EXPECT compile-fail
 * Slicing a move-only derived value reports the slicing error only.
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
    Base b = d;
    return b.K();
}
