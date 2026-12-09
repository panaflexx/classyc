/* oop-5b-properties-errors.cy — OOP 5b: property misuse is diagnosed.
 * Expect exactly these 11 errors (one each, no follow-on errors):
 *   19 private: ClassyC has no access modifiers
 *   20 property Weight needs a get accessor
 *   21 property Mixed: give both accessors bodies, or neither
 *   22 static properties are not supported yet
 *   23 only an auto-property has an initializer
 *   26 Rename: property Name is read-only (constructors only)
 *   28 V hides virtual property V; declare it override
 *   32 property Name is read-only (outside a constructor)
 *   33 property Area is read-only
 *   34 compound assignment of property V: object evaluated twice
 *   35 cannot take the address of property V
 *   ./bin/classyc -I include sketch/oop-5b-properties-errors.cy -eg
 */
class Box {
    String Name { get; }
    double Area => 4.0;
    int Size { get; private set; }
    int Weight { set { } }
    int Mixed { get; set { } }
    static int Count { get; set; }
    int Computed { get { return 1; } } = 5;
    virtual int V { get; set; }
    Box() { Name = "ok"; }
    void Rename() { Name = "no"; }
};
class Big : Box { int V { get; set; } };
Box *make(void) { return new Box(); }
int main() {
    Box *b = new Box();
    b.Name = "x";
    b.Area = 2;
    make().V += 1;
    void *p = &b.V;
    delete b;
    return 0;
}
