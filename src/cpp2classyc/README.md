# cpp2classyc

A lightweight `libclang`-powered C++→ClassyC binding generator, written in ClassyC and built with `cyborg`.

It parses a C++ header using the host's `libclang` (handling templates, inline methods, overloads, namespaces, and the real system `libstdc++`/`libc++` headers) and generates two files:

- **`<out>_shim.cpp`** — thin `extern "C"` C++ wrapper handling mangling, `std::string`/`std::string_view`, virtual/base upcasts, and catching C++ exceptions so they never unwind across MIR frames.
- **`<out>.cyh`** — idiomatic ClassyC header exposing value-first RAII wrapper classes (`~T()` + move-only ownership), C#-style properties for public C++ fields, overloaded constructors/methods, scoped enums, namespace static classes, and `CppException`.

## Build & Run (via `cyborg`)

```bash
cd src/cpp2classyc
../../bin/cyborg build --release
../../bin/cyborg run -- demo/widget.hpp -o .demo-build/widget
```

## End-to-End Demo (JIT + AOT)

```bash
bash src/cpp2classyc/run-demo.sh
```

This builds `cpp2classyc` with `cyborg`, compiles `demo/widget.cpp` with `clang++`, generates `widget_shim.cpp` + `widget.cyh` from `demo/widget.hpp`, and runs `demo/test_demo.cy` in both ClassyC JIT (`-eg`) and ClassyC AOT (`classyc-aot.sh`), verifying:

- Value structs with public fields mapped to ClassyC properties (`a.x`, `ux.y = 2.0`)
- Overloaded constructors, methods, static methods, and namespace free functions (`demo.add(...)`)
- `std::string` ↔ ClassyC `String` conversion
- Scoped `enum class` (`Color_Blue`)
- Deterministic C++ RAII (`~Greeter()`) on ClassyC scope exit + `move` ownership transfer
- Polymorphic C++ inheritance & virtual dispatch across the boundary (`c.AsShape()`, `demo.describe_shape(&cs)`)
- C++ `std::runtime_error` / `std::invalid_argument` caught cleanly as ClassyC `CppException`

## Usage

```text
cpp2classyc <header.hpp> -o <out_prefix> [options] [-- <clang args...>]

options:
  -o PREFIX            write PREFIX_shim.cpp and PREFIX.cyh
  --prefix NAME        C shim symbol prefix (default: basename of PREFIX)
  --include PATH       #include spelling used in shim.cpp (default: absolute header path)
  --filter-dir DIR     also extract declarations from headers under DIR (repeatable)
  --only-classes LIST  comma-separated class/struct names to bind
  --skip-methods LIST  comma-separated method/function names to skip
  --ns-prefix          always prefix class/enum names with their C++ namespace
  --no-free-funcs      skip free / namespace functions
  -I DIR               forward -I DIR to libclang
  -D MACRO             forward -D MACRO to libclang
```

## Real-world C++ features handled

- Multi-header libraries via `--filter-dir` and `--only-classes`
- CRTP / transitive inheritance (`WidgetCRTP<T> : public Widget : public Object` → `AsWidget()` + inherited method forwarding)
- Intrusive reference counting (`inc_ref()` / `dec_ref()`, e.g. `nanogui::Object`) mapped to ClassyC RAII destructors
- C++ default parameter values expanded to overloaded ClassyC wrappers (evaluated natively by the C++ compiler)
- `std::function<...>` callbacks bridged to ClassyC lambdas / function pointers
- `std::string` / `std::string_view` ↔ ClassyC `String`, scoped & nested enums, public fields → properties, and `std::exception` → `CppException`

See [`examples/nanogui-cpp-interop/`](../../examples/nanogui-cpp-interop/README.md) for a full NanoGUI2 example.

## Layout

| File | Role |
|---|---|
| `cyproj.toml` | `cyborg` project manifest (`libs = ["clang"]`) |
| `cpp2classyc.cy` | CLI entry point |
| `model.h` | Extracted C++ IR model (`CppModule`, `CppClass`, `CppFunc`, `CppEnum`, `CppType`) |
| `parser.h` | Two-pass `libclang` AST walker + Clang resource-dir auto-detection |
| `emit.h` | `*_shim.cpp` and `*.cyh` code generator |
| `demo/` | Sample C++17 library (`widget.hpp`/`widget.cpp`) and ClassyC test (`test_demo.cy`) |
| `run-demo.sh` | Automated end-to-end build + JIT/AOT verification script |
