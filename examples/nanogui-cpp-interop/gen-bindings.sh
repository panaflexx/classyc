#!/usr/bin/env sh
# Incremental pre_build step invoked by cyborg:
#   1. Builds src/cpp2classyc (via cyborg) if missing or out of date
#   2. Runs cpp2classyc on nanogui_entry.hpp -> build/cpp/nanogui_gen.{cyh,_shim.cpp}
#   3. Compiles build/cpp/libnanogui_shim.so (shared by both cyborg JIT & AOT)
#
# Set NANOGUI_DIR=/path/to/nanogui2 to override the default ($HOME/src/nanogui2).
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
NANOGUI_DIR="${NANOGUI_DIR:-$HOME/src/nanogui2}"
OUT_DIR="$SCRIPT_DIR/build/cpp"
TOOL="$OUT_DIR/cpp2classyc"
CYH="$OUT_DIR/nanogui_gen.cyh"
SHIM_CPP="$OUT_DIR/nanogui_gen_shim.cpp"
SHIM_SO="$OUT_DIR/libnanogui_shim.so"

if [ ! -f "$NANOGUI_DIR/libnanogui.so" ]; then
    echo "gen-bindings: $NANOGUI_DIR/libnanogui.so not found (set NANOGUI_DIR=/path/to/nanogui2)" >&2
    exit 1
fi

# Symlink NanoGUI's resources/ dir (Theme loads resources/Roboto-Italic.ttf,
# Roboto-BoldItalic.ttf, NotoColorEmoji.ttf relative to cwd).
if [ -d "$NANOGUI_DIR/resources" ] && [ ! -e "$SCRIPT_DIR/resources" ]; then
    ln -s "$NANOGUI_DIR/resources" "$SCRIPT_DIR/resources"
fi

mkdir -p "$OUT_DIR"

# 1. Build cpp2classyc via cyborg if missing or any source changed
need_tool=0
if [ ! -x "$TOOL" ]; then
    need_tool=1
else
    for f in "$REPO_ROOT"/src/cpp2classyc/*.cy "$REPO_ROOT"/src/cpp2classyc/*.h "$REPO_ROOT"/src/cpp2classyc/cyproj.toml; do
        if [ "$f" -nt "$TOOL" ]; then
            need_tool=1
            break
        fi
    done
fi

if [ "$need_tool" -eq 1 ]; then
    (cd "$REPO_ROOT/src/cpp2classyc" && \
        "$REPO_ROOT/bin/cyborg" build --release -o "$TOOL")
fi

# 2. Regenerate bindings if missing or entry header / tool is newer
if [ ! -f "$CYH" ] || [ ! -f "$SHIM_CPP" ] || \
   [ "$SCRIPT_DIR/nanogui_entry.hpp" -nt "$CYH" ] || \
   [ "$TOOL" -nt "$CYH" ]; then
    "$TOOL" \
        "$SCRIPT_DIR/nanogui_entry.hpp" \
        -o "$OUT_DIR/nanogui_gen" \
        --prefix ng \
        --filter-dir "$NANOGUI_DIR/include/nanogui" \
        --only-classes Object,Widget,Screen,Window,Layout,BoxLayout,GroupLayout,Label,Button,CheckBox,Slider,ProgressBar,TextBox,Vector2i,Vector2f,Color \
        --skip-methods do_widget_cleanup \
        -I "$NANOGUI_DIR/include" \
        -I "$NANOGUI_DIR/ext/nanovgd/src" \
        -I "$NANOGUI_DIR/ext/glfw/include" \
        -DNANOGUI_USE_OPENGL -DNANOGUI_SHARED
fi

# 3. Compile shared shim if missing or shim source / libnanogui.so is newer
if [ ! -f "$SHIM_SO" ] || [ "$SHIM_CPP" -nt "$SHIM_SO" ] || \
   [ "$NANOGUI_DIR/libnanogui.so" -nt "$SHIM_SO" ]; then
    clang++ -std=c++17 -O2 -fPIC -shared -Wno-inconsistent-missing-override \
        -I "$NANOGUI_DIR/include" \
        -I "$NANOGUI_DIR/ext/nanovgd/src" \
        -I "$NANOGUI_DIR/ext/glfw/include" \
        -DNANOGUI_USE_OPENGL -DNANOGUI_SHARED \
        "$SHIM_CPP" "$NANOGUI_DIR/libnanogui.so" \
        -Wl,-rpath,"$NANOGUI_DIR" \
        -o "$SHIM_SO"
fi
