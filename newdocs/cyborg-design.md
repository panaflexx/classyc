# `cyborg` & `cyproj` — Project & Build Tool Design

Status: **Draft design (2026-12-13)**

`cyborg` is ClassyC's meta-build and project runner. It reads a single declarative
TOML project manifest (`cyproj.toml` or `<name>.cyproj`), resolves optional URL
resources with explicit user permission and SHA-256 pinning, and drives the
ClassyC toolchain directly — **JIT** (`classyc -eg`) for sub-second development
runs and **incremental AOT** (`classyc` → `b2obj` → link) for native executables
and libraries.

Unlike C/C++ wrappers that have to emit CMake or Ninja files, `cyborg` owns the
full stack (`classyc`, `b2obj`, `classyc-lsp`, `include/`).

---

## 1. Design goals

1. **SDK-style `.csproj` conventions, `Cargo.toml` syntax.** A minimal project
   should be one line (`name = "hello"`), auto-discovering `main.cy` or
   `src/**/*.cy` with zero boilerplate.
2. **First-class C interop.** Includes, defines, system libraries, `pkg-config`,
   macOS frameworks, vendored `.c` files, and per-OS overrides are native fields,
   not workarounds.
3. **JIT-first dev loop, AOT release builds.** `cyborg run` executes immediately
   via `classyc -eg`; `cyborg build` produces a cached, incremental native
   binary via `b2obj`.
4. **Safe URL resource fetching.** Projects can pull single-header C libraries
   (e.g. `stb_image.h`), `.cy` modules, archives, or assets by URL, gated by
   explicit consent, SHA-256 verification in `cyborg.lock`, and an `--offline`
   mode.
5. **Static parseability for `classyc-lsp`.** Every source list, include path,
   define, and compiler flag is declarative so the LSP server can configure
   itself without executing build scripts.
6. **Dogfooded in ClassyC.** `cyborg` itself is written in ClassyC and compiled
   AOT into `bin/cyborg` with zero external runtime dependencies.

---

## 2. Manifest discovery & minimal example

`cyborg` searches the current directory (then walks parent directories until a
git root or filesystem root) for:

1. `cyproj.toml`
2. A unique `*.cyproj` file in the directory (e.g. `arcade.cyproj`)

A minimal project needs only:

```toml
name = "hello"
```

With no explicit `sources`, `cyborg` defaults to `src/**/*.cy` if `src/` exists,
otherwise `main.cy` (or `*.cy` in the project root excluding `tests/`).

---

## 3. Full `cyproj` TOML format

```toml
# arcade.cyproj (or cyproj.toml)
name = "arcade"
version = "0.1.0"
kind = "exe"                    # exe | lib | test  (default: exe)
entry = "src/main.cy"           # optional; used for single-entry / docs
sources = ["src/**/*.cy", "vendor/sqlite3.c"]
exclude = ["src/**/*_test.cy"]
includes = ["include", "vendor"]
defines = ["APP_VERSION=1"]

[compiler]
opt = 2                         # 0..3 (default: 0 in debug, 3 in release)
exceptions = true               # false -> -fno-exceptions
object_guards = false           # true  -> -fobject-guards
auto_release = false            # true  -> -fauto-release
safety_errors = false           # true  -> -fsafety-errors
strict_memory = false           # true | "moves" | "borrow" | "xor" -> -fstrict-memory (see strict-memory-design.md)
warn_copy = false               # true  -> -Wcopy
extra_flags = []                # escape hatch passed to classyc

[link]
libs = ["m", "pthread"]
lib_dirs = []
pkg_config = ["raylib"]         # resolved via `pkg-config --cflags --libs`
extra_flags = []                # passed to system linker

[link.linux]
libs = ["GL", "dl"]

[link.macos]
frameworks = ["Cocoa", "IOKit", "OpenGL"]

[link.windows]
libs = ["opengl32", "gdi32", "winmm"]

[profile.debug]
opt = 1
debug = true                    # emits DWARF (-g)

[profile.release]
opt = 3
debug = false
exceptions = false

[fetch.stb_image]
url = "https://raw.githubusercontent.com/nothings/stb/master/stb_image.h"
dest = "vendor/stb_image.h"
# sha256 = "..."                # optional in cyproj; pinned in cyborg.lock

[fetch.font]
url = "https://example.org/fonts/pixel.ttf"
dest = "assets/pixel.ttf"

[fetch.miniaudio_bundle]
url = "https://example.org/releases/miniaudio-0.11.tar.gz"
dest = "vendor/miniaudio"
extract = true                  # extract .tar.gz / .zip into dest
strip = 1                       # strip leading archive path components

[deps]
# Local sibling projects (resolved recursively; adds their includes + outputs)
math = { path = "../math" }

[steps]
pre_build = ["mkdir -p build/assets && cp assets/*.ttf build/assets/"]
post_build = []
# build_script = "build.cy"     # optional: run via `classyc build.cy -eg`
```

### Multi-target workspaces (optional)

A repository with a shared library, an app, and tests can declare additional
targets in the same file:

```toml
[[target]]
name = "core"
kind = "lib"
sources = ["core/**/*.cy"]

[[target]]
name = "arcade"
kind = "exe"
sources = ["app/**/*.cy"]
uses = ["core"]

[[target]]
name = "unit"
kind = "test"
sources = ["tests/**/*.cy"]
uses = ["core"]
```

### Vendored `.c` files

If a listed source ends in `.c`, `cyborg` compiles it with `classyc` by default
(or with the host C compiler via `cc_sources = ["vendor/sqlite3.c"]` when a
third-party C library relies on GNU C extensions not supported by `classyc`).

---

## 4. URL resources, permissions & `cyborg.lock`

Pulling external headers, sources, and assets by URL is useful in C/ClassyC, but
silent network access during builds is a reproducibility and supply-chain
hazard. `cyborg` enforces four rules:

### 4.1 Explicit consent
When a `[fetch.<name>]` entry is not yet cached and its URL/host is not trusted,
`cyborg` pauses and prompts interactively:

```text
cyborg wants to download:
  url:  https://raw.githubusercontent.com/nothings/stb/master/stb_image.h
  dest: vendor/stb_image.h
Allow? [y]es / [n]o / [h]ost (trust raw.githubusercontent.com) / [a]ll this run:
```

- Approved hosts/URLs are stored in `~/.config/cyborg/trust.json` (never inside
  the repo).
- Non-interactive / CI flags:
  - `--allow-net`: approve downloads for the current invocation.
  - `--offline`: never open a network connection; fail if any resource is
    missing from the local cache.
- Without a TTY and without `--allow-net`, uncached fetches fail with a clear
  message rather than hanging.

### 4.2 Integrity & `cyborg.lock`
On first fetch, `cyborg` computes the SHA-256 of the downloaded payload and
writes `cyborg.lock` (JSON or TOML, intended to be checked into git):

```toml
# Generated by cyborg — do not edit by hand
lock_version = 1

[fetch.stb_image]
url = "https://raw.githubusercontent.com/nothings/stb/master/stb_image.h"
dest = "vendor/stb_image.h"
sha256 = "7a1d..."
size = 281412
```

- On subsequent builds/fetches, `cyborg` verifies the SHA-256 against
  `cyborg.lock` (and against `[fetch.<name>].sha256` if explicitly pinned in
  `cyproj`). A mismatch aborts the build.
- `cyborg update [name]` re-fetches and refreshes `cyborg.lock` (again requiring
  permission unless the host is trusted or `--allow-net` is set).

### 4.3 Security boundaries
- **No remote build scripts:** downloaded files/archives are strictly data or
  source code; `cyborg` never executes hooks found inside fetched archives.
- **Path confinement:** `dest` (and every entry inside an extracted archive)
  must resolve strictly inside the project root; `..` traversal, absolute paths,
  and symlinks escaping the project root are rejected.
- **Shared content-addressed cache:** payloads are stored under
  `~/.cache/cyborg/sha256/<hash>` and copied/hardlinked to `dest`, so clean
  rebuilds and offline work are instant.

---

## 5. CLI commands

```text
cyborg init [name]              Scaffold a minimal cyproj.toml + src/main.cy
cyborg run [opts] [-- args...]  Run via JIT (`classyc -eg`) by default
  --aot                         Build native binary first, then execute it
  --release | --profile NAME    Select build profile
  --target NAME                 Select target in multi-target project
  --allow-net | --offline       Network policy for [fetch.*]
cyborg build [opts]             Incremental AOT build (`classyc` -> `b2obj` -> link)
  -o PATH                       Override output binary path
  --release | --profile NAME    Select build profile
  --target NAME                 Select target (or all targets)
  --verbose                     Print every compiler/linker command
cyborg test [filter]            Build & run test targets (or tests/**/*.cy)
cyborg fetch [--allow-net]      Download & verify all [fetch.*] resources
cyborg update [name]            Re-fetch URL resources and update cyborg.lock
cyborg clean [--all]            Remove .cyborg/build/ (--all also cleans fetched files)
cyborg info                     Print resolved sources, flags, libs, and targets
```

### Single-file mode (no `cyproj` required)
`cyborg run tool.cy` works on a standalone file without creating a project.
Optional leading comment directives let 1-file tools declare link flags or
fetched headers:

```c
//#link sqlite3
//#pkg-config raylib
//#fetch https://raw.githubusercontent.com/nothings/stb/master/stb_image.h -> .cyborg/stb_image.h
```

---

## 6. Build pipeline & incremental caching

All build artifacts live under `.cyborg/` (gitignored):

```text
.cyborg/
  build/
    debug/
      src_main.bmir
      src_main.o
      src_main.deps        # tracked #include paths + mtimes/hashes
      mir-aot-runtime.o    # cached once per toolchain version
      mir-tls.o
      arcade               # final native executable
    release/
      ...
```

1. **JIT (`cyborg run`)**:
   - Ensures `[fetch.*]` resources exist and match `cyborg.lock`.
   - Runs `pre_build` steps (if any).
   - Resolves `pkg-config` flags and OS-specific `libs`/`frameworks`.
   - Invokes `classyc <flags> <includes> <defines> <sources...> -eg -- <args>`.
   - Note: if `cc_sources` are present, JIT automatically falls back to AOT (or
     links a temporary `.so`) and tells the user.
2. **AOT (`cyborg build`)**:
   - Precompiles `mir-aot-runtime.o` and `mir-tls.o` once into `.cyborg/build/`
     instead of recompiling them on every build (saving ~150–300 ms per build
     compared to `classyc-aot.sh`).
   - For each `.cy`/`.c` source whose source file, included headers, or compiler
     flags changed: runs `classyc -o <tu>.bmir` and `b2obj -O<N> <tu>.bmir <tu>.o`.
   - Links changed `.o` files + runtime `.o`s + `libs`/`frameworks` via `cc`.
3. **LSP integration (`classyc-lsp`)**:
   - `classyc-lsp` checks for `cyproj.toml` / `*.cyproj` at workspace root and
     loads `includes`, `defines`, and compiler flags automatically.
4. **Multi-TU global constructors (compiler follow-up)**:
   - Today, file-scope class default constructors run only in the TU defining
     `main`. Once multi-TU AOT projects are common under `cyborg`, emitting a
     `.init_array` (ELF) / `__mod_init_func` (Mach-O) pointer for each TU's
     `__classyc_static_init_<n>` in `b2obj`/`b2objmac` will make global
     constructors run across all TUs cleanly.

---

## 7. Implementation plan (in ClassyC)

`cyborg` can be built in ClassyC itself under `tools/cyborg/` and compiled AOT
to `bin/cyborg`, reusing the bundled headers:

- `cstring.h`, `list.h`, `map.h`, `set.h` — paths, globs, dep tables
- `file.h` — reading/writing manifests, `.deps`, cache files
- `httpclient.h` — HTTPS/HTTP downloads for `[fetch.*]`
- `dict.h` — `trust.json` / optional JSON metadata
- Compact TOML parser (~250 lines: tables, dotted keys, arrays, strings, ints,
  bools, `#` comments, `[[target]]`) + self-contained SHA-256 (~90 lines)

### Phased rollout
1. **Phase 1 — Core build & run**: TOML parser, `init`, `run` (JIT), `build`
   (AOT with cached `mir-aot-runtime.o`), `pkg-config`, OS overrides, profiles.
2. **Phase 2 — URL resources & trust**: `[fetch.*]`, interactive consent prompt,
   `~/.config/cyborg/trust.json`, SHA-256 verification, `cyborg.lock`,
   `~/.cache/cyborg/`, `--allow-net` / `--offline`, archive extraction.
3. **Phase 3 — Incremental & IDE**: per-TU `.bmir`/`.o` + header dep tracking,
   `cyborg test`, `[[target]]` & `[deps]`, `classyc-lsp` reading `cyproj`.
4. **Phase 4 — Escape hatches**: `[steps]` (`pre_build`/`post_build`), optional
   JIT `build.cy`, and single-file `//#` directives.
