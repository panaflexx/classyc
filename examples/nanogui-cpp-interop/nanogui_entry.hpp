/* nanogui_entry.hpp — umbrella header fed to cpp2classyc for NanoGUI2 interop */
#pragma once

#include <nanogui/nanogui.h>

namespace nanogui {

/* Convenience non-template constructors for Array<T, 2> aliases (Vector2i / Vector2f). */
inline Vector2i vec2i(int x, int y) { return Vector2i(x, y); }
inline Vector2f vec2f(float x, float y) { return Vector2f(x, y); }
inline int vec2i_x(const Vector2i &v) { return v.x(); }
inline int vec2i_y(const Vector2i &v) { return v.y(); }

} /* namespace nanogui */
