# Platform files

cyborg reads these to learn how this machine finds headers and libraries
and how it links. They are data: add a file for a new distro or OS, or fix a
path, without rebuilding anything. `cyborg platform` shows which files were
chosen and the values that came out.

## Choosing a file

cyborg detects:

| Variable | From | Examples |
|---|---|---|
| `os` | how cyborg was built | `linux`, `macos`, `windows` |
| `arch` | `uname -m`, normalized | `x86_64`, `aarch64` |
| `machine` | `uname -m` as is | `x86_64`, `arm64` |
| `distro` | `ID` in `/etc/os-release` | `ubuntu`, `fedora`, `arch` |
| `distro_like` | `ID_LIKE` in `/etc/os-release` | `debian`, `arch` |
| `libc` | `ld-musl-*` present → `musl` | `gnu`, `musl`, `darwin` |
| `triple` | the three above | `aarch64-linux-gnu`, `arm64-apple-darwin` |

Every file with a `match` table is a candidate. A file matches when each key
it gives matches (`distro` matches `ID` or any `ID_LIKE`; a key may list
several values). The file with the most matching keys wins; an exact `ID`
beats an `ID_LIKE`. `CLASSYC_PLATFORM=name` or `cyborg --platform name`
picks a file by name instead.

Files are looked up in `$XDG_CONFIG_HOME/classyc/platforms` (default
`~/.config/classyc/platforms`) before the installed ones, so a file there
with the same name replaces the shipped one.

## Layers

1. The chosen file's `extends` chain, base first (`unix` → `linux` →
   `linux-debian`).
2. `$XDG_CONFIG_HOME/classyc/platform.toml`: this machine's overrides.
3. The project's `[platform]` table.

A later layer's scalar replaces an earlier one and tables merge key by key.
A list replaces the earlier list, unless it's written as
`{ prepend = [...] }`, `{ append = [...] }` or `{ replace = [...] }`.

## Variables

Strings may use `${name}`: the detected values above, `${home}`,
`${env:NAME}`, and any `[probe.NAME]`. A list entry whose variable is empty
is dropped, so `"${homebrew}/lib"` disappears where there is no Homebrew.

A probe tries, in order, `env` (a variable), `run` (a command's first line of
output), `first_dir` (the first directory that exists) and `value`.

## Keys

```toml
format      = 1                    # required
description = "..."
extends     = "linux"
match       = { os = "linux", distro = ["debian", "ubuntu"], arch = "x86_64", libc = "gnu" }

[tools]
cc = "cc"                          # CC and AR in the environment win
ar = "ar"

[headers]
system     = [...]                 # classyc -nostdinc -isystem DIR, in order
frameworks = [...]                 # classyc -F DIR (macOS)

[libs]
dirs      = [...]                  # searched after the project's lib_dirs and pkg-config's -L
prefix    = "lib"
shared    = ".so"
static    = ".a"
versioned = ["lib${name}.so.*"]    # used when lib<name>.so (the -dev symlink) is missing
stubs     = { dirs = ["${sdk}/usr/lib"], suffix = ".tbd" }   # system libraries with no file (macOS)
ask_cc    = true                   # last resort: cc -print-file-name

[link]
exe_flags    = ["-rdynamic"]
shared_flags = ["-shared", "-Wl,-Bsymbolic"]   # ${file} is the library's file name
rpath        = "-Wl,-rpath,${dir}"
origin       = "$ORIGIN"           # the executable's directory, inside an rpath
system_libs  = ["m", "pthread", "dl"]          # linked into every executable
exe_suffix   = ""

[alias.m]                          # what a library name means here
jit  = "builtin"                   # already in classyc's process: don't load it
link = ["-lm"]                     # what to pass the linker (default -l<name>)
# lib = "other"                    # or: resolve this name instead
# framework = "OpenGL"             # or: a macOS framework

[hints]
"*"     = "install the development package for ${name}"
sqlite3 = "apt install libsqlite3-dev"
```
