/* string_builtins.h — header-extensible String builtin method table
 *
 * ClassyC recognizes `s.method(...)` on the built-in `String` type by looking
 * up a data-driven registry.  The compiler seeds the stock methods; this header
 * re-declares them with C23 attributes so new methods can be added here (plus a
 * matching c2m_str_* runtime function) without editing classyc.c.
 *
 * Attribute form:
 *   [[builtin_method(type, method, runtime_symbol, nargs, retkind [, "static"])]]
 *
 * type:
 *   "String"       — instance method on a String value / string literal
 *   "StringStatic" — type method: String.copy(...)  (or pass "static" as 6th arg)
 *   "ListString"   — method on List<String> (join)
 *
 * retkind: "String" | "size_t" | "int" | "char*" | "ListString"
 *
 * The dummy `static int` declarator only exists so attributes have a place to
 * hang; it is never referenced at runtime.
 */
#ifndef CLASSYC_STRING_BUILTINS_H
#define CLASSYC_STRING_BUILTINS_H

/* ── Instance methods ─────────────────────────────────────────────────── */

[[builtin_method("String", "Length", "c2m_str_length", 0, "size_t")]]
static int __bm_str_Length;

[[builtin_method("String", "Empty", "c2m_str_empty", 0, "int")]]
static int __bm_str_Empty;

[[builtin_method("String", "Substr", "c2m_str_substr", 2, "String")]]
static int __bm_str_Substr;

[[builtin_method("String", "IndexOf", "c2m_str_index_of", 1, "int")]]
static int __bm_str_IndexOf;

[[builtin_method("String", "LastIndexOf", "c2m_str_last_index_of", 1, "int")]]
static int __bm_str_LastIndexOf;

/* Replace is overloaded by arity (3 = positional, 2 = search-and-replace) */
[[builtin_method("String", "Replace", "c2m_str_replace", 3, "String")]]
static int __bm_str_Replace;

[[builtin_method("String", "Replace", "c2m_str_replace_all", 2, "String")]]
static int __bm_str_Replace_all;

[[builtin_method("String", "Upper", "c2m_str_upper", 0, "String")]]
static int __bm_str_Upper;

[[builtin_method("String", "Lower", "c2m_str_lower", 0, "String")]]
static int __bm_str_Lower;

[[builtin_method("String", "Clone", "c2m_str_clone", 0, "String")]]
static int __bm_str_Clone;

[[builtin_method("String", "Detach", "c2m_str_detach", 0, "String")]]
static int __bm_str_Detach;

[[builtin_method("String", "StartsWith", "c2m_str_starts_with", 1, "int")]]
static int __bm_str_StartsWith;

[[builtin_method("String", "EndsWith", "c2m_str_ends_with", 1, "int")]]
static int __bm_str_EndsWith;

[[builtin_method("String", "Contains", "c2m_str_contains", 1, "int")]]
static int __bm_str_Contains;

[[builtin_method("String", "Trim", "c2m_str_trim", 0, "String")]]
static int __bm_str_Trim;

[[builtin_method("String", "Split", "c2m_str_split", 1, "ListString")]]
static int __bm_str_Split;

[[builtin_method("String", "Equals", "c2m_str_equals", 1, "int")]]
static int __bm_str_Equals;

/* ── Static type methods ──────────────────────────────────────────────── */

[[builtin_method("String", "Copy", "c2m_str_copy", 2, "String", "static")]]
static int __bm_str_Copy;

[[builtin_method("String", "Attach", "c2m_str_attach", 1, "String", "static")]]
static int __bm_str_Attach;

/* ── List<String> methods that lower to the string runtime ────────────── */

[[builtin_method("ListString", "Join", "c2m_str_join", 1, "String")]]
static int __bm_str_Join;

#endif /* CLASSYC_STRING_BUILTINS_H */
