# ClassyC — verified documentation

ClassyC is C with classes, Strings, collections, closures, exceptions and a
memory model that cleans up after you, compiled by `classyc` (a C front end
on MIR) and run either JIT (`-eg`) or ahead of time (`classyc-aot.sh`).

These docs replace the older README.md / README-OOP.md / DOC/ material,
which has drifted from the compiler. **Every behaviour described here was
checked against the compiler on the `oop` branch on 2026-12-11.** Known
issues, the gdb note in [01](01-tools.md), and the suite counts in
[status](status.md) were checked again on 2026-12-13
(`sketch/issues-check/`, `sh bugs/run-bugs.sh`, `sh cy-validate/run-diag.sh`).
Every code sample is a file in [`snippets/`](snippets/) with its recorded output beside
it, and

```sh
sh newdocs/check.sh            # compile + run every snippet, diff the output
sh newdocs/check.sh --record   # re-record after an intended change
```

fails as soon as the compiler stops doing what the page says. Diagnostics
(warnings, errors) are part of the recorded output, so a new or lost warning
shows up too.

## Chapters

| | |
|---|---|
| [01 Tools](01-tools.md) | `classyc` options, JIT vs AOT, debugging with gdb, the other binaries |
| [02 Language basics](02-language.md) | what ClassyC adds to C: `auto`, for-in, `defer`, `?.` / `??`, `bool`, enums by name, `nameof` |
| [03 Strings](03-strings.md) | the `String` type, f-strings, methods, lifetimes, pitfalls |
| [04 Collections](04-collections.md) | `List`, `Map`, `Set`, pipelines, ownership of elements, `dict` |
| [05 Classes and values](05-classes.md) | fields, constructors, properties, initializers, copy / move / move-only |
| [06 Inheritance](06-inheritance.md) | `virtual` / `override` / `abstract` / `sealed`, `is` / `as`, construction order |
| [07 Interfaces](07-interfaces.md) | structural interfaces, `impl`, `Ref<I>`, `Any<I>` |
| [08 Exceptions](08-exceptions.md) | exception classes, `finally`, runtime guards, what unwinding cleans up |
| [09 Functions and events](09-funcs-events.md) | `Func<R(A...)>`, closures, bound methods, `Event` |
| [10 Generics](10-generics.md) | generic functions, classes and methods, constraints |
| [11 Reflection and JSON](11-reflection-json.md) | `TypeInfo`, `[[reflect]]` and `Invoke`, `json()`, `dict` |
| [12 Memory and safety](12-memory.md) | the whole memory model in one place, the ownership analyzer, guards |
| [13 Concurrency](13-concurrency.md) | fibers and channels, threads, TLS, atomics |
| [14 Libraries](14-libraries.md) | `file.h`, `sqlite.h` and the other bundled headers |
| [Known issues](known-issues.md) | every defect and doc mismatch found while writing these pages |
| [Status](status.md) | test-suite, example and benchmark results for this snapshot |
| [Language review](CLASSYC_LANGUAGE_REVIEW.md) | design review: strengths, footguns, suggested next steps |
| [Cyborg design](cyborg-design.md) | planned TOML project manifest (`cyproj`) and `cyborg` build/fetch tool |
| [Strict memory design](strict-memory-design.md) | planned `-fstrict-memory` three-tier move/copy/borrow checker via `midopt` + `[[unsafe]]` |

## Thirty-second tour

```c
#include <stdio.h>
#include "list.h"

class Shape {
    String Name;
    Shape(String n) { Name = n; }
    abstract double Area();
    virtual ~Shape() { }
};
class Circle : Shape {
    double R;
    Circle(String n, double r) : base(n) { R = r; }
    override double Area() { return 3.14159 * R * R; }
};

int main() {
    auto shapes = List<Shape*>();
    shapes.Owns();                                  // the list deletes its shapes
    shapes.Add(new Circle("sun", 2));
    for (Shape *s in shapes)
        printf("%s: %.1f\n", s.Name, s.Area());     // String prints with %s, no cast
    auto big = shapes.Where((Shape *s) => s.Area() > 10);
    printf("%s\n", f"{big.Count()} big shape(s)");
    return 0;
}                                                   // everything is freed here
```

```sh
./bin/classyc -I include tour.cy -eg       # JIT: compile and run
./classyc-aot.sh -I include tour.cy -o tour  # native executable
```
