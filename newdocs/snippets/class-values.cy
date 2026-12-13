/* Class values are values: copies own their Strings, resource classes move. */
// FLAGS: -Wcopy
#include <stdio.h>

class Person { String Name; int Age; };

class Handle {                      /* has a destructor, so it is move-only */
    int Fd;
    Handle(int fd) { Fd = fd; }
    ~Handle() { if (Fd != 0) printf("  close %d\n", Fd); }
};

Person make(int i) { Person p; p.Name = f"p{i}"; p.Age = i; return p; }   /* returning a local moves it */
int name_len(Person p) { return p.Name.Length(); }                       /* only reads: borrows, no copy */
void consume(Handle h) { printf("  consume %d\n", h.Fd); }               /* owns h, destroys it */

int main() {
    Person a = make(1);
    Person b = a;              /* a copy: b gets its own reference to the Name */
    b.Name = "changed";
    printf("a=%s b=%s len=%d\n", a.Name, b.Name, name_len(a));
    Person c = a;              /* a is never used again: the compiler moves instead */
    printf("c=%s\n", c.Name);

    printf("handles:\n");
    Handle h = Handle(3);
    Handle k = move h;         /* a plain copy would be an error */
    consume(move k);
    {
        Handle inner = Handle(4);
    }                          /* scope exit runs the destructor */
    printf("end of main\n");
    return 0;
}
