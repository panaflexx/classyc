/* EXPECT compile-fail */
class Box {
    int V;
    Box() { V = 1; }
    ~Box() { }
};
int main() {
    Box a = Box();
    Box b = move a;
    int x = a.V;
    int y = not_a_thing;
    return x + y;
}
