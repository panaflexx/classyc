# 07 Interfaces

Snippet: [`interfaces.cy`](snippets/interfaces.cy).

```c
interface Drawable { String Draw(); }
interface Sized { double Size { get; } }        // properties are allowed
```

A class satisfies an interface **structurally**: having the methods is
enough. `impl` states it and has the compiler check it at the class:

```c
class Box impl Drawable, Sized { ... }
```

Plain (non-polymorphic) classes implement interfaces too.

## Ref<I>: a view

```c
void render(Ref<Drawable> d) { printf("%s\n", d.Draw()); }

Button ok = Button("OK");
render(&ok);                          // C* converts to Ref<I>
Ref<Sized> sz = ref<Sized>(&b);       // explicit form
auto all = List<Ref<Drawable>>();     // views are plain data
```

`Ref<I>` is two words (object, interface table), allocates nothing and owns
nothing. Its target must outlive it.

## Any<I>: an owning handle

```c
Any<Drawable> *h = any<Drawable>(new Button("Go"));
render(h);                            // views as Ref<I>
delete h;                             // deletes the Button too
```

`Any<I>` can only be held by pointer.

## Asking at run time

On a polymorphic object, `is` can test for an interface and bind a view:

```c
if (w is Drawable d) printf("%s\n", d.Draw());
```

## Words

`Ref`, `ref`, `Any`, `any` are special only when followed by
`<Interface>`, so existing identifiers keep working.
