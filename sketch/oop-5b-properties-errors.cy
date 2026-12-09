/* oop-5b-properties-errors.cy — OOP 5b: property misuse is diagnosed.
 * Expect exactly these 12 errors (one each, no follow-on errors):
 *   20 private: ClassyC has no access modifiers
 *   21 property Weight needs a get accessor
 *   22 property Mixed: give both accessors bodies, or neither
 *   23 static properties are not supported yet
 *   24 only an auto-property has an initializer
 *   27 Rename: property Name is read-only (constructors only)
 *   29 V hides virtual property V; declare it override
 *   33 property Name is read-only (outside a constructor)
 *   34 property Area is read-only
 *   35 compound assignment of property V: object evaluated twice
 *   36 cannot take the address of property V
 *   40 Q is declared as both a property and a field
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
class Clash { int Q; int Q { get { return 1; } } };
