# NanoGUI2 C++ Interop Example

A **`cyborg`** project demonstrating live interop with the C++17 **`nanogui2`** GUI library (`~/src/nanogui2/libnanogui.so`) from ClassyC—in both **JIT** and **native AOT**—using auto-generated bindings from [`src/cpp2classyc`](../../src/cpp2classyc/README.md).

## How `cyborg` drives it

[`cyproj.toml`](cyproj.toml) wires everything cleanly:
- `[steps] pre_build = ["sh gen-bindings.sh"]` incrementally builds `cpp2classyc` (also via `cyborg`), generates `build/cpp/nanogui_gen.cyh` + `nanogui_gen_shim.cpp`, and compiles `build/cpp/libnanogui_shim.so` only when inputs change.
- `[link]` resolves `libs = ["nanogui_shim"]` from `lib_dirs = ["build/cpp"]` for both JIT (`dlopen`) and AOT (`-lnanogui_shim` with `$ORIGIN/../cpp` rpath).

## Running with `cyborg`

```bash
cd examples/nanogui-cpp-interop

# Launch the interactive NanoGUI desktop window via ClassyC JIT
../../bin/cyborg run

# Build and launch as a native AOT binary
../../bin/cyborg run --aot

# Headless smoke test (JIT and AOT)
../../bin/cyborg run -- --smoke
../../bin/cyborg run --aot -- --smoke

# Optimized release AOT build
../../bin/cyborg build --release
```

Set `NANOGUI_DIR=/path/to/nanogui2` if your NanoGUI2 checkout is not at `~/src/nanogui2`.

## What this exercises

- **Real C++17 library headers** (`<nanogui/nanogui.h>`) parsed live by `cpp2classyc` via `libclang`
- **CRTP inheritance** (`WidgetCRTP<T> : public Widget : public Object`) → `AsWidget()` / `AsLayout()` upcasts + inherited methods
- **Intrusive reference counting** (`Object::inc_ref` / `Object::dec_ref`) mapped automatically onto ClassyC RAII destructors (`~T()`)
- **Default C++ arguments** expanded into native ClassyC overloads
- **`std::function<...>` callbacks** wired directly to ClassyC lambdas (`() => { ... }`, `(bool) => { ... }`, `(float) => { ... }`)
- **`std::string` ↔ ClassyC `String`** conversions & C++ `std::exception` → ClassyC `CppException` translation
