#!/usr/bin/env bash
# End-to-end test for cpp2classyc:
#   1. Build cpp2classyc itself via cyborg (dogfooding cyborg!)
#   2. Compile demo/widget.cpp into a native C++ shared library & object
#   3. Run cpp2classyc on demo/widget.hpp -> widget_shim.cpp + widget.cyh
#   4. Compile widget_shim.cpp into shared library (for JIT) & object (for AOT)
#   5. Run demo/test_demo.cy in ClassyC JIT and ClassyC AOT, verify identical output
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
BUILD_DIR="$SCRIPT_DIR/.demo-build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "==> [1/5] Building cpp2classyc via cyborg..."
(cd "$SCRIPT_DIR" && "$REPO_ROOT/bin/cyborg" build --release -o "$BUILD_DIR/cpp2classyc")

echo "==> [2/5] Compiling C++ library (demo/widget.cpp)..."
clang++ -std=c++17 -O2 -fPIC -shared "$SCRIPT_DIR/demo/widget.cpp" -o "$BUILD_DIR/libwidget.so"
clang++ -std=c++17 -O2 -fPIC -c "$SCRIPT_DIR/demo/widget.cpp" -o "$BUILD_DIR/widget.o"

echo "==> [3/5] Generating ClassyC bindings from demo/widget.hpp..."
"$BUILD_DIR/cpp2classyc" "$SCRIPT_DIR/demo/widget.hpp" -o "$BUILD_DIR/widget"

echo "==> [4/5] Compiling generated C++ shim (JIT .so and AOT .o)..."
clang++ -std=c++17 -O2 -fPIC -shared "$BUILD_DIR/widget_shim.cpp" \
    "$BUILD_DIR/libwidget.so" -Wl,-rpath,"$BUILD_DIR" -o "$BUILD_DIR/libwidget_shim.so"
clang++ -std=c++17 -O2 -fPIC -c "$BUILD_DIR/widget_shim.cpp" -o "$BUILD_DIR/widget_shim.o"

echo "==> [5a/5] Running demo/test_demo.cy via ClassyC JIT..."
"$REPO_ROOT/bin/classyc" -I "$REPO_ROOT/include" -I "$BUILD_DIR" \
    "$SCRIPT_DIR/demo/test_demo.cy" \
    -l"$BUILD_DIR/libwidget_shim.so" -eg | tee "$BUILD_DIR/jit.out"

echo "==> [5b/5] Building & running demo/test_demo.cy via ClassyC AOT..."
"$REPO_ROOT/classyc-aot.sh" -I "$REPO_ROOT/include" -I "$BUILD_DIR" \
    "$SCRIPT_DIR/demo/test_demo.cy" \
    "$BUILD_DIR/widget_shim.o" "$BUILD_DIR/widget.o" -lstdc++ \
    -o "$BUILD_DIR/test_demo_aot"
"$BUILD_DIR/test_demo_aot" | tee "$BUILD_DIR/aot.out"

diff -u "$BUILD_DIR/jit.out" "$BUILD_DIR/aot.out"
echo "==> JIT and AOT outputs match identically!"
