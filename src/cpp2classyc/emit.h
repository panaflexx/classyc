/* emit.h — generates <out>_shim.cpp (extern "C" bridge) and <out>.cyh (ClassyC API) */

#ifndef CPP2CLASSYC_EMIT_H
#define CPP2CLASSYC_EMIT_H

#include <stdio.h>
#include "model.h"

/* ---- Type formatting helpers ---- */

/* C ABI type (non-callback) crossing between _shim.cpp and .cyh extern declarations. */
static String c_abi_type(CppType t, bool is_return) {
    switch (t.Kind) {
    case TY_VOID:       return "void";
    case TY_BOOL:       return "bool";
    case TY_CHAR:       return "char";
    case TY_SCHAR:      return "signed char";
    case TY_UCHAR:      return "unsigned char";
    case TY_SHORT:      return "short";
    case TY_USHORT:     return "unsigned short";
    case TY_INT:        return "int";
    case TY_UINT:       return "unsigned int";
    case TY_LONG:       return "long";
    case TY_ULONG:      return "unsigned long";
    case TY_LONGLONG:   return "long long";
    case TY_ULONGLONG:  return "unsigned long long";
    case TY_FLOAT:      return "float";
    case TY_DOUBLE:     return "double";
    case TY_CSTR:       return "const char *";
    case TY_STD_STRING: return is_return ? "char *" : "const char *";
    case TY_STD_SV:     return is_return ? "char *" : "const char *";
    case TY_ENUM:       return "int";
    case TY_CLASS_VAL:  return "void *";
    case TY_CLASS_REF:  return "void *";
    case TY_CLASS_PTR:  return "void *";
    case TY_VOID_PTR:   return t.IsConst ? "const void *" : "void *";
    default:            return "void";
    }
}

/* Format a parameter declaration (handles C function pointer syntax cleanly). */
static String format_c_param(CppType t, String name) {
    switch (t.Kind) {
    case TY_FN_VOID:         return f"void (*{name})(void)";
    case TY_FN_BOOL:         return f"void (*{name})(bool)";
    case TY_FN_INT:          return f"void (*{name})(int)";
    case TY_FN_FLOAT:        return f"void (*{name})(float)";
    case TY_FN_DOUBLE:       return f"void (*{name})(double)";
    case TY_FN_STR:          return f"void (*{name})(const char *)";
    case TY_FN_STR_RET_BOOL: return f"bool (*{name})(const char *)";
    default:                 return c_abi_type(t, false) + " " + name;
    }
}

static String format_cy_param(CppType t, String name) {
    if (t.IsCallback()) return format_c_param(t, name);
    if (t.IsClass()) return t.CyName + " *" + name;
    return t.CyName + " " + name;
}

static String cy_param_sig_type(CppType t) {
    switch (t.Kind) {
    case TY_FN_VOID:         return "fn_void";
    case TY_FN_BOOL:         return "fn_bool";
    case TY_FN_INT:          return "fn_int";
    case TY_FN_FLOAT:        return "fn_float";
    case TY_FN_DOUBLE:       return "fn_double";
    case TY_FN_STR:          return "fn_str";
    case TY_FN_STR_RET_BOOL: return "fn_str_bool";
    default:
        if (t.IsClass()) return t.CyName + "*";
        return t.CyName;
    }
}

static String cy_ret_type(CppType t) {
    return t.CyName;
}

static String cpp_default_ret(CppType t) {
    switch (t.Kind) {
    case TY_VOID:       return "";
    case TY_BOOL:       return "false";
    case TY_FLOAT:      return "0.0f";
    case TY_DOUBLE:     return "0.0";
    case TY_CSTR:
    case TY_STD_STRING:
    case TY_STD_SV:
    case TY_CLASS_VAL:
    case TY_CLASS_REF:
    case TY_CLASS_PTR:
    case TY_VOID_PTR:   return "nullptr";
    default:            return "0";
    }
}

/* Expression inside C++ shim converting C ABI param to the C++ call argument. */
static String shim_arg_expr(CppParam p) {
    switch (p.Type.Kind) {
    case TY_STD_STRING:
        return f"std::string({p.Name} ? {p.Name} : \"\")";
    case TY_STD_SV:
        return f"std::string_view({p.Name} ? {p.Name} : \"\")";
    case TY_ENUM:
        return f"static_cast<{p.Type.CppSpelling}>({p.Name})";
    case TY_CLASS_VAL:
        return f"*static_cast<const {p.Type.CppSpelling} *>({p.Name})";
    case TY_CLASS_REF:
        if (p.Type.IsConst) return f"*static_cast<const {p.Type.CppSpelling} *>({p.Name})";
        return f"*static_cast<{p.Type.CppSpelling} *>({p.Name})";
    case TY_CLASS_PTR:
        if (p.Type.IsConst) return f"static_cast<const {p.Type.CppSpelling} *>({p.Name})";
        return f"static_cast<{p.Type.CppSpelling} *>({p.Name})";
    case TY_FN_VOID:
        return f"({p.Name} ? std::function<void()>([{p.Name}]() {{ {p.Name}(); }}) : std::function<void()>())";
    case TY_FN_BOOL:
        return f"({p.Name} ? std::function<void(bool)>([{p.Name}](bool _a) {{ {p.Name}(_a); }}) : std::function<void(bool)>())";
    case TY_FN_INT:
        return f"({p.Name} ? std::function<void(int)>([{p.Name}](int _a) {{ {p.Name}(_a); }}) : std::function<void(int)>())";
    case TY_FN_FLOAT:
        return f"({p.Name} ? std::function<void(float)>([{p.Name}](float _a) {{ {p.Name}(_a); }}) : std::function<void(float)>())";
    case TY_FN_DOUBLE:
        return f"({p.Name} ? std::function<void(double)>([{p.Name}](double _a) {{ {p.Name}(_a); }}) : std::function<void(double)>())";
    case TY_FN_STR:
        return f"({p.Name} ? std::function<void(const std::string &)>([{p.Name}](const std::string &_a) {{ {p.Name}(_a.c_str()); }}) : std::function<void(const std::string &)>())";
    case TY_FN_STR_RET_BOOL:
        return f"({p.Name} ? std::function<bool(const std::string &)>([{p.Name}](const std::string &_a) -> bool {{ return {p.Name}(_a.c_str()); }}) : std::function<bool(const std::string &)>())";
    default:
        return p.Name;
    }
}

/* Expression inside ClassyC wrapper passing a ClassyC param to the C ABI extern. */
static String cy_arg_expr(CppParam p) {
    switch (p.Type.Kind) {
    case TY_STD_STRING:
    case TY_STD_SV:
        return f"(const char *) {p.Name}";
    case TY_ENUM:
        return f"(int) {p.Name}";
    case TY_CLASS_VAL:
    case TY_CLASS_REF:
    case TY_CLASS_PTR:
        return f"({p.Name} ? {p.Name}._ptr : null)";
    default:
        return p.Name;
    }
}

static String cy_sig_key_n(String name, CppFunc *fn, int n) {
    String k = name + "(";
    for (int i = 0; i < n; i++) {
        if (i > 0) k += ",";
        k += cy_param_sig_type(fn.Params.Get(i).Type);
    }
    k += ")";
    return k;
}

static bool list_contains_str(List<String> *lst, String s) {
    for (int i = 0; i < lst.Count(); i++) {
        if (lst.Get(i) == s) return true;
    }
    return false;
}

static String build_c_params_n(CppFunc *fn, int n, bool has_self) {
    String s = "";
    if (has_self) s += "void *_self";
    for (int i = 0; i < n; i++) {
        if (has_self || i > 0) s += ", ";
        CppParam p = fn.Params.Get(i);
        s += format_c_param(p.Type, p.Name);
    }
    if (s.Empty()) s = "void";
    return s;
}

static String build_cy_params_n(CppFunc *fn, int n) {
    String s = "";
    for (int i = 0; i < n; i++) {
        if (i > 0) s += ", ";
        CppParam p = fn.Params.Get(i);
        s += format_cy_param(p.Type, p.Name);
    }
    return s;
}

static String build_shim_call_args_n(CppFunc *fn, int n) {
    String s = "";
    for (int i = 0; i < n; i++) {
        if (i > 0) s += ", ";
        s += shim_arg_expr(fn.Params.Get(i));
    }
    return s;
}

static String build_cy_call_args_n(CppFunc *fn, int n, bool has_self) {
    String s = "";
    if (has_self) s += "_ptr";
    for (int i = 0; i < n; i++) {
        if (has_self || i > 0) s += ", ";
        s += cy_arg_expr(fn.Params.Get(i));
    }
    return s;
}

/* Emit the try/catch body of a single C++ shim function. */
static void emit_shim_body(StrBuf *sb, String pfx, CppType ret, String call_expr, CppModule *mod) {
    sb.Line(f"    _{pfx}_err.clear();");
    sb.Line("    try {");
    switch (ret.Kind) {
    case TY_VOID:
        sb.Line(f"        {call_expr};");
        sb.Line("        return;");
        break;
    case TY_STD_STRING:
        sb.Line(f"        std::string _r = {call_expr};");
        sb.Line(f"        return _{pfx}_dup_str(_r.data(), _r.size());");
        break;
    case TY_STD_SV:
        sb.Line(f"        std::string_view _r = {call_expr};");
        sb.Line(f"        return _{pfx}_dup_str(_r.data(), _r.size());");
        break;
    case TY_ENUM:
        sb.Line(f"        return static_cast<int>({call_expr});");
        break;
    case TY_CLASS_VAL: {
        CppClass *rcls = mod.FindClassByQual(ret.CppSpelling);
        if (rcls != null && rcls.UsesRefCount) {
            sb.Line(f"        auto *_obj = new {ret.CppSpelling}({call_expr});");
            sb.Line("        _obj->inc_ref();");
            sb.Line("        return static_cast<void *>(_obj);");
        } else {
            sb.Line(f"        return static_cast<void *>(new {ret.CppSpelling}({call_expr}));");
        }
        break;
    }
    case TY_CLASS_REF:
        sb.Line(f"        return const_cast<void *>(static_cast<const void *>(&({call_expr})));");
        break;
    case TY_CLASS_PTR:
        sb.Line(f"        return const_cast<void *>(static_cast<const void *>({call_expr}));");
        break;
    default:
        sb.Line(f"        return {call_expr};");
        break;
    }
    sb.Line("    } catch (const std::exception &_e) {");
    sb.Line(f"        _{pfx}_err = _e.what() ? _e.what() : \"std::exception\";");
    sb.Line("    } catch (...) {");
    sb.Line(f"        _{pfx}_err = \"unknown C++ exception\";");
    sb.Line("    }");
    if (ret.Kind != TY_VOID) {
        sb.Line(f"    return {cpp_default_ret(ret)};");
    }
}

/* Emit the body of a ClassyC wrapper method/function calling SHIM_SYM. */
static void emit_cy_call_body(StrBuf *sb, String pfx, String indent, CppType ret,
                              String shim_sym, String args) {
    switch (ret.Kind) {
    case TY_VOID:
        sb.Line(f"{indent}{shim_sym}({args});");
        sb.Line(f"{indent}_{pfx}_check_err();");
        break;
    case TY_STD_STRING:
    case TY_STD_SV:
        sb.Line(f"{indent}char *_raw = {shim_sym}({args});");
        sb.Line(f"{indent}_{pfx}_check_err();");
        sb.Line(f"{indent}if (!_raw) return \"\";");
        sb.Line(f"{indent}String _s = (String) _raw;");
        sb.Line(f"{indent}_{pfx}_free_str(_raw);");
        sb.Line(f"{indent}return _s;");
        break;
    case TY_ENUM:
        sb.Line(f"{indent}int _r = {shim_sym}({args});");
        sb.Line(f"{indent}_{pfx}_check_err();");
        sb.Line(f"{indent}return ({ret.CyName}) _r;");
        break;
    case TY_CLASS_VAL:
        sb.Line(f"{indent}void *_r = {shim_sym}({args});");
        sb.Line(f"{indent}_{pfx}_check_err();");
        sb.Line(f"{indent}return {ret.CyName}(_CyCppRaw(_r, true));");
        break;
    case TY_CLASS_REF:
    case TY_CLASS_PTR:
        sb.Line(f"{indent}void *_r = {shim_sym}({args});");
        sb.Line(f"{indent}_{pfx}_check_err();");
        sb.Line(f"{indent}return {ret.CyName}(_CyCppRaw(_r, false));");
        break;
    default:
        sb.Line(f"{indent}{ret.CyName} _r = {shim_sym}({args});");
        sb.Line(f"{indent}_{pfx}_check_err();");
        sb.Line(f"{indent}return _r;");
        break;
    }
}

/* Helper to emit one method (and its default-arg prefix overloads) onto a class. */
static void emit_class_method(CppModule *mod, CppClass *cls, CppClass *owner_cls,
                              CppFunc *m, int uid, bool is_inherited,
                              List<String> *used_sigs,
                              StrBuf *shim, StrBuf *cy_externs, StrBuf *cy_classes) {
    String pfx = mod.Prefix;
    String cid = cpp_ident(cls.CppQualName);
    String base_name = safe_ident(m.Name);

    if (!m.IsSupported) {
        if (!is_inherited) {
            cy_classes.Line(f"    /* skipped method {m.Name}: {m.SkipReason} */");
        }
        return;
    }

    for (int arity = m.MinArgs; arity <= m.MaxSupportedArgs; arity++) {
        String cy_mname = base_name;
        String sk = cy_sig_key_n(cy_mname, m, arity);
        if (list_contains_str(used_sigs, sk)) {
            if (is_inherited) continue;
            /* Disambiguate colliding own overloads (e.g. std::string vs std::string_view) */
            int suffix = 2;
            while (list_contains_str(used_sigs, sk)) {
                cy_mname = f"{base_name}_{suffix}";
                sk = cy_sig_key_n(cy_mname, m, arity);
                suffix++;
            }
        }
        used_sigs.Add(sk);

        String msym = f"_{pfx}_{cid}_m_{base_name}_{uid}_{arity}";
        String cret = c_abi_type(m.RetType, true);
        String cparams = build_c_params_n(m, arity, !m.IsStatic);
        String cyparams = build_cy_params_n(m, arity);
        String shim_args = build_shim_call_args_n(m, arity);
        String cy_args = build_cy_call_args_n(m, arity, !m.IsStatic);

        shim.Line(f"{cret} {msym}({cparams}) {{");
        String call_expr = "";
        if (m.IsStatic) {
            call_expr = f"{owner_cls.CppQualName}::{m.Name}({shim_args})";
        } else if (is_inherited) {
            if (m.IsConst) {
                call_expr = f"static_cast<const {owner_cls.CppQualName} *>(static_cast<const {cls.CppQualName} *>(_self))->{m.Name}({shim_args})";
            } else {
                call_expr = f"static_cast<{owner_cls.CppQualName} *>(static_cast<{cls.CppQualName} *>(_self))->{m.Name}({shim_args})";
            }
        } else if (m.IsConst) {
            call_expr = f"static_cast<const {cls.CppQualName} *>(_self)->{m.Name}({shim_args})";
        } else {
            call_expr = f"static_cast<{cls.CppQualName} *>(_self)->{m.Name}({shim_args})";
        }
        emit_shim_body(shim, pfx, m.RetType, call_expr, mod);
        shim.Line("}");

        cy_externs.Line(f"extern {cret} {msym}({cparams});");

        String stat_kw = m.IsStatic ? "static " : "";
        cy_classes.Line(f"    {stat_kw}{cy_ret_type(m.RetType)} {cy_mname}({cyparams}) {{");
        emit_cy_call_body(cy_classes, pfx, "        ", m.RetType, msym, cy_args);
        cy_classes.Line("    }");
    }
}

class EmitResult {
    String Shim;
    String Cyh;
    EmitResult() { Shim = ""; Cyh = ""; }
};

/* Generate both Shim (.cpp) and Cyh (.cyh) from MOD. */
EmitResult emit_bindings(CppModule *mod) {
    String pfx = mod.Prefix;
    StrBuf shim;
    StrBuf cyh;
    StrBuf cy_externs;

    /* ---- Preamble: shim.cpp ---- */
    shim.Line("/* Generated by cpp2classyc — do not edit by hand. */");
    shim.Line(f"#include \"{mod.IncludeSpelling}\"");
    shim.Line("#include <cstdlib>");
    shim.Line("#include <cstring>");
    shim.Line("#include <exception>");
    shim.Line("#include <functional>");
    shim.Line("#include <string>");
    shim.Line("#include <string_view>");
    shim.Line("#include <utility>");
    shim.Line("");
    shim.Line(f"static thread_local std::string _{pfx}_err;");
    shim.Line("");
    shim.Line(f"static char *_{pfx}_dup_str(const char *s, size_t n) {{");
    shim.Line("    char *out = static_cast<char *>(std::malloc(n + 1));");
    shim.Line("    if (!out) return nullptr;");
    shim.Line("    if (n > 0) std::memcpy(out, s, n);");
    shim.Line("    out[n] = '\\0';");
    shim.Line("    return out;");
    shim.Line("}");
    shim.Line("");
    shim.Line("extern \"C\" {");
    shim.Line("");
    shim.Line(f"const char *_{pfx}_last_error(void) {{");
    shim.Line(f"    return _{pfx}_err.empty() ? nullptr : _{pfx}_err.c_str();");
    shim.Line("}");
    shim.Line(f"void _{pfx}_clear_error(void) {{ _{pfx}_err.clear(); }}");
    shim.Line(f"void _{pfx}_free_str(char *p) {{ std::free(p); }}");
    shim.Line("");

    /* ---- Preamble: .cyh ---- */
    String guard = "CPP2CLASSYC_" + pfx.Upper() + "_CYH";
    cyh.Line("/* Generated by cpp2classyc — do not edit by hand. */");
    cyh.Line(f"#ifndef {guard}");
    cyh.Line(f"#define {guard}");
    cyh.Line("");
    cyh.Line("#ifndef CY_CPP_RUNTIME_DEFINED");
    cyh.Line("#define CY_CPP_RUNTIME_DEFINED");
    cyh.Line("class CppException : Exception {");
    cyh.Line("    CppException(String msg) : base(msg) { }");
    cyh.Line("};");
    cyh.Line("class _CyCppRaw {");
    cyh.Line("    void *P;");
    cyh.Line("    bool Own;");
    cyh.Line("    _CyCppRaw(void *p, bool own) { P = p; Own = own; }");
    cyh.Line("};");
    cyh.Line("#endif");
    cyh.Line("");

    cy_externs.Line(f"extern const char *_{pfx}_last_error(void);");
    cy_externs.Line(f"extern void _{pfx}_clear_error(void);");
    cy_externs.Line(f"extern void _{pfx}_free_str(char *p);");

    /* ---- Enums ---- */
    if (mod.Enums.Count() > 0) {
        cyh.Line("/* ---- Enums ---- */");
        for (int i = 0; i < mod.Enums.Count(); i++) {
            CppEnum *en = mod.Enums.Get(i);
            if (en.Values.Count() == 0) continue;
            cyh.Line(f"enum {en.CyName} {{");
            for (int j = 0; j < en.Values.Count(); j++) {
                CppEnumVal ev = en.Values.Get(j);
                String ename = en.IsScoped ? (en.CyName + "_" + ev.Name) : ev.Name;
                String comma = (j + 1 < en.Values.Count()) ? "," : "";
                cyh.Line(f"    {ename} = {ev.Value}{comma}");
            }
            cyh.Line("};");
        }
        cyh.Line("");
    }

    /* ---- Classes ---- */
    StrBuf cy_classes;

    for (int ci = 0; ci < mod.Classes.Count(); ci++) {
        CppClass *cls = mod.Classes.Get(ci);
        String cid = cpp_ident(cls.CppQualName);

        shim.Line(f"/* ---- class {cls.CppQualName} ---- */");

        /* Destructor / release */
        String dtor_sym = f"_{pfx}_{cid}_dtor";
        bool can_destroy = cls.UsesRefCount || (!cls.HasDeletedDtor && !cls.HasNonPublicDtor);
        if (can_destroy) {
            shim.Line(f"void {dtor_sym}(void *_self) {{");
            if (cls.UsesRefCount) {
                shim.Line(f"    static_cast<{cls.CppQualName} *>(_self)->dec_ref();");
            } else {
                shim.Line(f"    delete static_cast<{cls.CppQualName} *>(_self);");
            }
            shim.Line("}");
            cy_externs.Line(f"extern void {dtor_sym}(void *_self);");
        }

        cy_classes.Line(f"class {cls.CyName} {{");
        cy_classes.Line("    void *_ptr;");
        cy_classes.Line("    bool _owned;");
        cy_classes.Line("");
        cy_classes.Line(f"    ~{cls.CyName}() {{");
        if (can_destroy) {
            cy_classes.Line(f"        if (_owned && _ptr) {{ {dtor_sym}(_ptr); _ptr = null; }}");
        } else {
            cy_classes.Line("        _ptr = null;");
        }
        cy_classes.Line("    }");
        cy_classes.Line("    bool IsNull() { return _ptr == null; }");
        cy_classes.Line("    void Detach() { _owned = false; }");

        /* Constructors (including default-argument prefix overloads) */
        List<String> used_ctor_sigs;
        if (!cls.IsAbstract) {
            if (!cls.HasUserCtor) {
                String csym = f"_{pfx}_{cid}_ctor_default";
                shim.Line(f"void *{csym}(void) {{");
                shim.Line(f"    _{pfx}_err.clear();");
                shim.Line("    try {");
                shim.Line(f"        auto *_obj = new {cls.CppQualName}();");
                if (cls.UsesRefCount) shim.Line("        _obj->inc_ref();");
                shim.Line("        return static_cast<void *>(_obj);");
                shim.Line("    } catch (const std::exception &_e) {");
                shim.Line(f"        _{pfx}_err = _e.what() ? _e.what() : \"std::exception\";");
                shim.Line("    } catch (...) {");
                shim.Line(f"        _{pfx}_err = \"unknown C++ exception\";");
                shim.Line("    }");
                shim.Line("    return nullptr;");
                shim.Line("}");
                cy_externs.Line(f"extern void *{csym}(void);");
                cy_classes.Line(f"    {cls.CyName}() {{");
                cy_classes.Line(f"        _ptr = {csym}();");
                cy_classes.Line("        _owned = (_ptr != null);");
                cy_classes.Line(f"        _{pfx}_check_err();");
                cy_classes.Line("    }");
            } else {
                for (int k = 0; k < cls.Ctors.Count(); k++) {
                    CppFunc *ctor = cls.Ctors.Get(k);
                    if (!ctor.IsSupported) {
                        cy_classes.Line(f"    /* skipped ctor: {ctor.SkipReason} */");
                        continue;
                    }
                    for (int arity = ctor.MinArgs; arity <= ctor.MaxSupportedArgs; arity++) {
                        String sk = cy_sig_key_n(cls.CyName, ctor, arity);
                        if (list_contains_str(&used_ctor_sigs, sk)) continue;
                        used_ctor_sigs.Add(sk);

                        String csym = f"_{pfx}_{cid}_ctor_{k}_{arity}";
                        String cparams = build_c_params_n(ctor, arity, false);
                        String cyparams = build_cy_params_n(ctor, arity);
                        String shim_args = build_shim_call_args_n(ctor, arity);
                        String cy_args = build_cy_call_args_n(ctor, arity, false);

                        shim.Line(f"void *{csym}({cparams}) {{");
                        shim.Line(f"    _{pfx}_err.clear();");
                        shim.Line("    try {");
                        shim.Line(f"        auto *_obj = new {cls.CppQualName}({shim_args});");
                        if (cls.UsesRefCount) shim.Line("        _obj->inc_ref();");
                        shim.Line("        return static_cast<void *>(_obj);");
                        shim.Line("    } catch (const std::exception &_e) {");
                        shim.Line(f"        _{pfx}_err = _e.what() ? _e.what() : \"std::exception\";");
                        shim.Line("    } catch (...) {");
                        shim.Line(f"        _{pfx}_err = \"unknown C++ exception\";");
                        shim.Line("    }");
                        shim.Line("    return nullptr;");
                        shim.Line("}");

                        cy_externs.Line(f"extern void *{csym}({cparams});");
                        cy_classes.Line(f"    {cls.CyName}({cyparams}) {{");
                        cy_classes.Line(f"        _ptr = {csym}({cy_args});");
                        cy_classes.Line("        _owned = (_ptr != null);");
                        cy_classes.Line(f"        _{pfx}_check_err();");
                        cy_classes.Line("    }");
                    }
                }
            }
        }
        /* Internal raw-pointer constructor placed last so user ctors win conversion matches. */
        cy_classes.Line(f"    {cls.CyName}(_CyCppRaw _r) {{ _ptr = _r.P; _owned = _r.Own; }}");

        /* Upcast helpers for public ancestor classes in this module */
        for (int bi = 0; bi < cls.BaseQualNames.Count(); bi++) {
            String bqn = cls.BaseQualNames.Get(bi);
            CppClass *base_cls = mod.FindClassByQual(bqn);
            if (base_cls == null) continue;
            String bid = cpp_ident(bqn);
            String up_sym = f"_{pfx}_{cid}_as_{bid}";

            shim.Line(f"void *{up_sym}(void *_self) {{");
            shim.Line(f"    return static_cast<void *>(static_cast<{bqn} *>(static_cast<{cls.CppQualName} *>(_self)));");
            shim.Line("}");
            cy_externs.Line(f"extern void *{up_sym}(void *_self);");

            cy_classes.Line(f"    {base_cls.CyName} As{base_cls.CyName}() {{");
            cy_classes.Line(f"        return {base_cls.CyName}(_CyCppRaw({up_sym}(_ptr), false));");
            cy_classes.Line("    }");
        }

        /* Public fields -> ClassyC properties */
        List<String> used_prop_names;
        for (int fi = 0; fi < cls.Fields.Count(); fi++) {
            CppField f = cls.Fields.Get(fi);
            String pname = safe_ident(f.Name);
            used_prop_names.Add(pname);
            String gsym = f"_{pfx}_{cid}_get_{pname}";
            String ssym = f"_{pfx}_{cid}_set_{pname}";
            String ret_c = c_abi_type(f.Type, true);
            String arg_c = c_abi_type(f.Type, false);

            shim.Line(f"{ret_c} {gsym}(void *_self) {{");
            String field_expr = f"static_cast<{cls.CppQualName} *>(_self)->{f.Name}";
            emit_shim_body(&shim, pfx, f.Type, field_expr, mod);
            shim.Line("}");
            cy_externs.Line(f"extern {ret_c} {gsym}(void *_self);");

            if (!f.IsConst) {
                shim.Line(f"void {ssym}(void *_self, {arg_c} value) {{");
                CppParam vp;
                vp.Name = "value";
                vp.Type = f.Type;
                String vexpr = shim_arg_expr(vp);
                shim.Line(f"    _{pfx}_err.clear();");
                shim.Line("    try {");
                shim.Line(f"        static_cast<{cls.CppQualName} *>(_self)->{f.Name} = {vexpr};");
                shim.Line("    } catch (const std::exception &_e) {");
                shim.Line(f"        _{pfx}_err = _e.what() ? _e.what() : \"std::exception\";");
                shim.Line("    } catch (...) {");
                shim.Line(f"        _{pfx}_err = \"unknown C++ exception\";");
                shim.Line("    }");
                shim.Line("}");
                cy_externs.Line(f"extern void {ssym}(void *_self, {arg_c} value);");
            }

            cy_classes.Line(f"    {f.Type.CyName} {pname} {{");
            cy_classes.Line("        get {");
            emit_cy_call_body(&cy_classes, pfx, "            ", f.Type, gsym, "_ptr");
            cy_classes.Line("        }");
            if (!f.IsConst) {
                CppParam vp;
                vp.Name = "value";
                vp.Type = f.Type;
                String varg = cy_arg_expr(vp);
                cy_classes.Line("        set {");
                cy_classes.Line(f"            {ssym}(_ptr, {varg});");
                cy_classes.Line(f"            _{pfx}_check_err();");
                cy_classes.Line("        }");
            }
            cy_classes.Line("    }");
        }

        /* Own public methods */
        List<String> used_method_sigs;
        int uid = 0;
        for (int mi = 0; mi < cls.Methods.Count(); mi++) {
            CppFunc *m = cls.Methods.Get(mi);
            if (list_contains_str(&used_prop_names, safe_ident(m.Name))) continue;
            emit_class_method(mod, cls, cls, m, uid++, false, &used_method_sigs,
                              &shim, &cy_externs, &cy_classes);
        }

        /* Inherited public non-static methods from ancestor classes in this module */
        for (int bi = 0; bi < cls.BaseQualNames.Count(); bi++) {
            CppClass *base_cls = mod.FindClassByQual(cls.BaseQualNames.Get(bi));
            if (base_cls == null) continue;
            for (int mi = 0; mi < base_cls.Methods.Count(); mi++) {
                CppFunc *m = base_cls.Methods.Get(mi);
                if (m.IsStatic) continue;
                if (list_contains_str(&used_prop_names, safe_ident(m.Name))) continue;
                emit_class_method(mod, cls, base_cls, m, uid++, true, &used_method_sigs,
                                  &shim, &cy_externs, &cy_classes);
            }
        }

        cy_classes.Line("};");
        cy_classes.Line("");
        shim.Line("");
    }

    /* ---- Free functions ---- */
    StrBuf cy_funcs;
    List<String> seen_ns;
    List<String> used_global_names;

    for (int fi = 0; fi < mod.Functions.Count(); fi++) {
        CppFunc *fn = mod.Functions.Get(fi);
        if (!fn.Namespace.Empty() && !list_contains_str(&seen_ns, fn.Namespace)) {
            seen_ns.Add(fn.Namespace);
        }
    }

    /* Global free functions */
    for (int fi = 0; fi < mod.Functions.Count(); fi++) {
        CppFunc *fn = mod.Functions.Get(fi);
        if (!fn.Namespace.Empty()) continue;
        if (!fn.IsSupported) {
            cy_funcs.Line(f"/* skipped function {fn.Name}: {fn.SkipReason} */");
            continue;
        }
        for (int arity = fn.MinArgs; arity <= fn.MaxSupportedArgs; arity++) {
            String cy_fname = safe_ident(fn.Name);
            int suffix = 2;
            while (list_contains_str(&used_global_names, cy_fname)) {
                cy_fname = f"{safe_ident(fn.Name)}_{suffix}";
                suffix++;
            }
            used_global_names.Add(cy_fname);

            String fsym = f"_{pfx}_fn_{safe_ident(fn.Name)}_{fi}_{arity}";
            String cret = c_abi_type(fn.RetType, true);
            String cparams = build_c_params_n(fn, arity, false);
            String cyparams = build_cy_params_n(fn, arity);
            String shim_args = build_shim_call_args_n(fn, arity);
            String cy_args = build_cy_call_args_n(fn, arity, false);

            shim.Line(f"{cret} {fsym}({cparams}) {{");
            emit_shim_body(&shim, pfx, fn.RetType, f"::{fn.Name}({shim_args})", mod);
            shim.Line("}");
            cy_externs.Line(f"extern {cret} {fsym}({cparams});");

            cy_funcs.Line(f"static inline {cy_ret_type(fn.RetType)} {cy_fname}({cyparams}) {{");
            emit_cy_call_body(&cy_funcs, pfx, "    ", fn.RetType, fsym, cy_args);
            cy_funcs.Line("}");
        }
    }

    /* Namespace free functions grouped into namespace classes */
    for (int ni = 0; ni < seen_ns.Count(); ni++) {
        String ns = seen_ns.Get(ni);
        String ns_cy = cpp_ident(ns);
        cy_funcs.Line(f"class {ns_cy} {{");
        List<String> used_ns_sigs;

        for (int fi = 0; fi < mod.Functions.Count(); fi++) {
            CppFunc *fn = mod.Functions.Get(fi);
            if (fn.Namespace != ns) continue;
            if (!fn.IsSupported) {
                cy_funcs.Line(f"    /* skipped {fn.CppQualName}: {fn.SkipReason} */");
                continue;
            }
            for (int arity = fn.MinArgs; arity <= fn.MaxSupportedArgs; arity++) {
                String base_fname = safe_ident(fn.Name);
                String cy_fname = base_fname;
                String sk = cy_sig_key_n(cy_fname, fn, arity);
                if (list_contains_str(&used_ns_sigs, sk)) continue;
                used_ns_sigs.Add(sk);

                String fsym = f"_{pfx}_{ns_cy}_fn_{base_fname}_{fi}_{arity}";
                String cret = c_abi_type(fn.RetType, true);
                String cparams = build_c_params_n(fn, arity, false);
                String cyparams = build_cy_params_n(fn, arity);
                String shim_args = build_shim_call_args_n(fn, arity);
                String cy_args = build_cy_call_args_n(fn, arity, false);

                shim.Line(f"{cret} {fsym}({cparams}) {{");
                emit_shim_body(&shim, pfx, fn.RetType, f"{fn.CppQualName}({shim_args})", mod);
                shim.Line("}");
                cy_externs.Line(f"extern {cret} {fsym}({cparams});");

                cy_funcs.Line(f"    static {cy_ret_type(fn.RetType)} {cy_fname}({cyparams}) {{");
                emit_cy_call_body(&cy_funcs, pfx, "        ", fn.RetType, fsym, cy_args);
                cy_funcs.Line("    }");
            }
        }
        cy_funcs.Line("};");
        cy_funcs.Line("");
    }

    /* ---- Assemble final files ---- */
    shim.Line("} /* extern \"C\" */");

    cyh.Line("/* ---- C ABI shim imports ---- */");
    cyh.Append(cy_externs.ToString());
    cyh.Line("");
    cyh.Line(f"static inline void _{pfx}_check_err(void) {{");
    cyh.Line(f"    const char *_err = _{pfx}_last_error();");
    cyh.Line("    if (_err && _err[0]) {");
    cyh.Line("        String _msg = (String) _err;");
    cyh.Line(f"        _{pfx}_clear_error();");
    cyh.Line("        throw new CppException(_msg);");
    cyh.Line("    }");
    cyh.Line("}");
    cyh.Line("");
    cyh.Line("/* ---- C++ Class Wrappers ---- */");
    cyh.Append(cy_classes.ToString());
    cyh.Line("/* ---- Free & Namespace Functions ---- */");
    cyh.Append(cy_funcs.ToString());
    cyh.Line(f"#endif /* {guard} */");

    EmitResult res;
    res.Shim = shim.ToString();
    res.Cyh = cyh.ToString();
    return res;
}

#endif /* CPP2CLASSYC_EMIT_H */
