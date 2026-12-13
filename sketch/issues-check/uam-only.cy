/* EXPECT compile-fail */
class Box {
    int V;
    Box() { V = 1; }
    ~Box() { }
};
int main() {
    Box a = Box();
    Box b = move a;
    return a.V;
}
