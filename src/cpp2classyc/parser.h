/* parser.h — libclang C++ AST walker populating CppModule */

#ifndef CPP2CLASSYC_PARSER_H
#define CPP2CLASSYC_PARSER_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <clang-c/Index.h>
#include "file.h"
#include "model.h"

static String cx_str(CXString s) {
    const char *cs = clang_getCString(s);
    String out = cs ? (String) cs : "";
    clang_disposeString(s);
    return out;
}

/* Decide whether cursor C lies in the target header(s) (main file or --filter-dir). */
static bool cursor_in_scope(CXCursor c, CppModule *mod) {
    CXSourceLocation loc = clang_getCursorLocation(c);
    if (mod.FilterDirs.Count() == 0) {
        return clang_Location_isFromMainFile(loc) != 0;
    }
    if (clang_Location_isFromMainFile(loc)) return true;
    CXFile f = null;
    unsigned line = 0, col = 0, off = 0;
    clang_getExpansionLocation(loc, &f, &line, &col, &off);
    if (!f) return false;
    String fname = cx_str(clang_getFileName(f));
    if (fname.Empty()) return false;
    for (int i = 0; i < mod.FilterDirs.Count(); i++) {
        if (fname.StartsWith(mod.FilterDirs.Get(i))) return true;
    }
    return false;
}

/* Build fully qualified C++ name (e.g. demo::Greeter) by walking semantic parents. */
static String cursor_qual_name(CXCursor c) {
    String name = cx_str(clang_getCursorSpelling(c));
    CXCursor p = clang_getCursorSemanticParent(c);
    while (!clang_Cursor_isNull(p)) {
        enum CXCursorKind pk = clang_getCursorKind(p);
        if (pk == CXCursor_Namespace || pk == CXCursor_ClassDecl || pk == CXCursor_StructDecl) {
            String pn = cx_str(clang_getCursorSpelling(p));
            if (!pn.Empty()) name = pn + "::" + name;
            p = clang_getCursorSemanticParent(p);
        } else {
            break;
        }
    }
    return name;
}

static String cursor_namespace(CXCursor c) {
    String ns = "";
    CXCursor p = clang_getCursorSemanticParent(c);
    while (!clang_Cursor_isNull(p)) {
        enum CXCursorKind pk = clang_getCursorKind(p);
        if (pk == CXCursor_Namespace) {
            String pn = cx_str(clang_getCursorSpelling(p));
            if (!pn.Empty()) {
                ns = ns.Empty() ? pn : (pn + "::" + ns);
            }
            p = clang_getCursorSemanticParent(p);
        } else if (pk == CXCursor_ClassDecl || pk == CXCursor_StructDecl) {
            p = clang_getCursorSemanticParent(p);
        } else {
            break;
        }
    }
    return ns;
}

static String cursor_owner_class(CXCursor c) {
    CXCursor p = clang_getCursorSemanticParent(c);
    if (!clang_Cursor_isNull(p)) {
        enum CXCursorKind pk = clang_getCursorKind(p);
        if (pk == CXCursor_ClassDecl || pk == CXCursor_StructDecl) {
            return cx_str(clang_getCursorSpelling(p));
        }
    }
    return "";
}

static bool is_std_string_spelling(String s) {
    return s == "std::string" ||
           s == "class std::basic_string<char>" ||
           s == "std::basic_string<char>" ||
           s == "std::__cxx11::basic_string<char>" ||
           s == "class std::__cxx11::basic_string<char>" ||
           s.StartsWith("std::basic_string<char,") ||
           s.StartsWith("class std::basic_string<char,") ||
           s.StartsWith("std::__cxx11::basic_string<char,") ||
           s.StartsWith("class std::__cxx11::basic_string<char,") ||
           s.StartsWith("std::__1::basic_string<char");
}

static bool is_std_sv_spelling(String s) {
    return s == "std::string_view" ||
           s == "class std::basic_string_view<char>" ||
           s == "std::basic_string_view<char>" ||
           s.StartsWith("std::basic_string_view<char,") ||
           s.StartsWith("class std::basic_string_view<char,") ||
           s.StartsWith("std::__1::basic_string_view<char");
}

static String strip_qualifiers(String s) {
    String r = s.Trim();
    if (r.StartsWith("const ")) r = r.Substr(6, r.Length() - 6).Trim();
    if (r.StartsWith("class ")) r = r.Substr(6, r.Length() - 6).Trim();
    if (r.StartsWith("struct ")) r = r.Substr(7, r.Length() - 7).Trim();
    if (r.StartsWith("enum ")) r = r.Substr(5, r.Length() - 5).Trim();
    if (r.EndsWith(" const")) r = r.Substr(0, r.Length() - 6).Trim();
    if (r.EndsWith("&")) r = r.Substr(0, r.Length() - 1).Trim();
    if (r.StartsWith("const ")) r = r.Substr(6, r.Length() - 6).Trim();
    return r;
}

/* Detect common std::function<...> callback signatures. */
static int match_std_function(String s) {
    String r = strip_qualifiers(s);
    if (!r.StartsWith("std::function<") && !r.StartsWith("std::__1::function<")) {
        return TY_UNSUPPORTED;
    }
    int lt = r.IndexOf("<");
    int gt = r.LastIndexOf(">");
    if (lt < 0 || gt <= lt) return TY_UNSUPPORTED;
    String inner = r.Substr(lt + 1, gt - lt - 1).Trim();
    /* Normalize spaces for reliable matching */
    String norm = inner.Replace("  ", " ");

    if (norm == "void()" || norm == "void ()" || norm == "void(void)") return TY_FN_VOID;
    if (norm == "void(bool)" || norm == "void (bool)") return TY_FN_BOOL;
    if (norm == "void(int)" || norm == "void (int)") return TY_FN_INT;
    if (norm == "void(float)" || norm == "void (float)") return TY_FN_FLOAT;
    if (norm == "void(double)" || norm == "void (double)") return TY_FN_DOUBLE;
    if (norm.StartsWith("void(") && (norm.Contains("basic_string<char") || norm.Contains("std::string"))) {
        if (!norm.Contains(",")) return TY_FN_STR;
    }
    if (norm.StartsWith("bool(") && (norm.Contains("basic_string<char") || norm.Contains("std::string"))) {
        if (!norm.Contains(",")) return TY_FN_STR_RET_BOOL;
    }
    return TY_UNSUPPORTED;
}

/* Map a libclang CXType into our normalized CppType. */
static CppType map_cx_type(CXType t, CppModule *mod) {
    CppType res;
    CXType canon = clang_getCanonicalType(t);
    String raw_spell = cx_str(clang_getTypeSpelling(t));
    String canon_spell = cx_str(clang_getTypeSpelling(canon));
    res.IsConst = clang_isConstQualifiedType(t) != 0 || clang_isConstQualifiedType(canon) != 0;

    String stripped_raw = strip_qualifiers(raw_spell);
    String stripped_canon = strip_qualifiers(canon_spell);

    /* Check std::function<...> callbacks (by value or const&) */
    int fn_kind = match_std_function(stripped_raw);
    if (fn_kind == TY_UNSUPPORTED) fn_kind = match_std_function(stripped_canon);
    if (fn_kind != TY_UNSUPPORTED) {
        res.Kind = fn_kind;
        res.CppSpelling = stripped_raw;
        res.CyName = "callback";
        return res;
    }

    /* Check std::string / std::string_view by value */
    if (canon.kind != CXType_LValueReference && canon.kind != CXType_Pointer) {
        if (is_std_string_spelling(stripped_raw) || is_std_string_spelling(stripped_canon)) {
            res.Kind = TY_STD_STRING;
            res.CppSpelling = "std::string";
            res.CyName = "String";
            return res;
        }
        if (is_std_sv_spelling(stripped_raw) || is_std_sv_spelling(stripped_canon)) {
            res.Kind = TY_STD_SV;
            res.CppSpelling = "std::string_view";
            res.CyName = "String";
            return res;
        }
    }

    switch (canon.kind) {
    case CXType_Void:
        res.Kind = TY_VOID; res.CppSpelling = "void"; res.CyName = "void"; return res;
    case CXType_Bool:
        res.Kind = TY_BOOL; res.CppSpelling = "bool"; res.CyName = "bool"; return res;
    case CXType_Char_S:
    case CXType_Char_U:
        res.Kind = TY_CHAR; res.CppSpelling = "char"; res.CyName = "char"; return res;
    case CXType_SChar:
        res.Kind = TY_SCHAR; res.CppSpelling = "signed char"; res.CyName = "signed char"; return res;
    case CXType_UChar:
        res.Kind = TY_UCHAR; res.CppSpelling = "unsigned char"; res.CyName = "unsigned char"; return res;
    case CXType_Short:
        res.Kind = TY_SHORT; res.CppSpelling = "short"; res.CyName = "short"; return res;
    case CXType_UShort:
        res.Kind = TY_USHORT; res.CppSpelling = "unsigned short"; res.CyName = "unsigned short"; return res;
    case CXType_Int:
        res.Kind = TY_INT; res.CppSpelling = "int"; res.CyName = "int"; return res;
    case CXType_UInt:
        res.Kind = TY_UINT; res.CppSpelling = "unsigned int"; res.CyName = "unsigned int"; return res;
    case CXType_Long:
        res.Kind = TY_LONG; res.CppSpelling = "long"; res.CyName = "long"; return res;
    case CXType_ULong:
        res.Kind = TY_ULONG; res.CppSpelling = "unsigned long"; res.CyName = "unsigned long"; return res;
    case CXType_LongLong:
        res.Kind = TY_LONGLONG; res.CppSpelling = "long long"; res.CyName = "long long"; return res;
    case CXType_ULongLong:
        res.Kind = TY_ULONGLONG; res.CppSpelling = "unsigned long long"; res.CyName = "unsigned long long"; return res;
    case CXType_Float:
        res.Kind = TY_FLOAT; res.CppSpelling = "float"; res.CyName = "float"; return res;
    case CXType_Double:
        res.Kind = TY_DOUBLE; res.CppSpelling = "double"; res.CyName = "double"; return res;

    case CXType_Enum: {
        CXCursor decl = clang_getTypeDeclaration(canon);
        String qn = cursor_qual_name(decl);
        CppEnum *en = mod.FindEnumByQual(qn);
        if (en != null) {
            res.Kind = TY_ENUM;
            res.CppSpelling = qn;
            res.CyName = en.CyName;
            return res;
        }
        return res;
    }

    case CXType_Record: {
        CXCursor decl = clang_getTypeDeclaration(canon);
        String qn = cursor_qual_name(decl);
        CppClass *cls = mod.FindClassByQual(qn);
        if (cls == null) cls = mod.FindClassByCanon(stripped_canon);
        if (cls == null) cls = mod.FindClassByQual(stripped_raw);
        if (cls != null) {
            res.Kind = TY_CLASS_VAL;
            res.CppSpelling = cls.CppQualName;
            res.CyName = cls.CyName;
            return res;
        }
        return res;
    }

    case CXType_LValueReference: {
        CXType pt = clang_getPointeeType(canon);
        CXType pt_canon = clang_getCanonicalType(pt);
        String pt_raw = strip_qualifiers(cx_str(clang_getTypeSpelling(pt)));
        String pt_cs = strip_qualifiers(cx_str(clang_getTypeSpelling(pt_canon)));
        bool pt_const = clang_isConstQualifiedType(pt) != 0 || clang_isConstQualifiedType(pt_canon) != 0;

        if (pt_const && (is_std_string_spelling(pt_raw) || is_std_string_spelling(pt_cs))) {
            res.Kind = TY_STD_STRING;
            res.CppSpelling = "const std::string&";
            res.CyName = "String";
            res.IsConst = true;
            return res;
        }
        /* const primitive& or const enum& -> pass/return by value cleanly */
        if (pt_const && pt_canon.kind != CXType_Record && pt_canon.kind != CXType_Pointer) {
            CppType inner = map_cx_type(pt, mod);
            if (inner.IsSupported() && !inner.IsClass() && !inner.IsCallback()) {
                return inner;
            }
        }
        if (pt_canon.kind == CXType_Record) {
            CXCursor decl = clang_getTypeDeclaration(pt_canon);
            String qn = cursor_qual_name(decl);
            CppClass *cls = mod.FindClassByQual(qn);
            if (cls == null) cls = mod.FindClassByCanon(pt_cs);
            if (cls == null) cls = mod.FindClassByQual(pt_raw);
            if (cls != null) {
                res.Kind = TY_CLASS_REF;
                res.CppSpelling = cls.CppQualName;
                res.CyName = cls.CyName;
                res.IsConst = pt_const;
                return res;
            }
        }
        return res;
    }

    case CXType_Pointer: {
        CXType pt = clang_getPointeeType(canon);
        CXType pt_canon = clang_getCanonicalType(pt);
        String pt_raw = strip_qualifiers(cx_str(clang_getTypeSpelling(pt)));
        String pt_cs = strip_qualifiers(cx_str(clang_getTypeSpelling(pt_canon)));
        bool pt_const = clang_isConstQualifiedType(pt) != 0 || clang_isConstQualifiedType(pt_canon) != 0;

        if (pt_canon.kind == CXType_Char_S || pt_canon.kind == CXType_Char_U) {
            if (pt_const) {
                res.Kind = TY_CSTR;
                res.CppSpelling = "const char *";
                res.CyName = "const char *";
                res.IsConst = true;
                return res;
            }
        }
        if (pt_canon.kind == CXType_Void) {
            res.Kind = TY_VOID_PTR;
            res.CppSpelling = pt_const ? "const void *" : "void *";
            res.CyName = pt_const ? "const void *" : "void *";
            res.IsConst = pt_const;
            return res;
        }
        if (pt_canon.kind == CXType_Record) {
            CXCursor decl = clang_getTypeDeclaration(pt_canon);
            String qn = cursor_qual_name(decl);
            CppClass *cls = mod.FindClassByQual(qn);
            if (cls == null) cls = mod.FindClassByCanon(pt_cs);
            if (cls == null) cls = mod.FindClassByQual(pt_raw);
            if (cls != null) {
                res.Kind = TY_CLASS_PTR;
                res.CppSpelling = cls.CppQualName;
                res.CyName = cls.CyName;
                res.IsConst = pt_const;
                return res;
            }
        }
        return res;
    }

    default:
        return res;
    }
}

/* Detect whether a ParmDecl has a default argument (= expr) by inspecting its tokens. */
static bool parm_has_default_arg(CXCursor parm) {
    CXTranslationUnit tu = clang_Cursor_getTranslationUnit(parm);
    if (!tu) return false;
    CXSourceRange range = clang_getCursorExtent(parm);
    CXToken *tokens = null;
    unsigned ntok = 0;
    clang_tokenize(tu, range, &tokens, &ntok);
    bool found = false;
    int depth = 0;
    for (unsigned i = 0; i < ntok; i++) {
        String sp = cx_str(clang_getTokenSpelling(tu, tokens[i]));
        if (sp == "(" || sp == "<" || sp == "[" || sp == "{") depth++;
        else if (sp == ")" || sp == ">" || sp == "]" || sp == "}") { if (depth > 0) depth--; }
        else if (sp == "=" && depth == 0) {
            found = true;
            break;
        }
    }
    if (tokens) clang_disposeTokens(tu, tokens, ntok);
    return found;
}

/* ---- Two-pass AST visitors ---- */

class VisitState {
    CppModule *Mod;
    CppClass *CurClass;
    CppEnum *CurEnum;
    VisitState() { Mod = null; CurClass = null; CurEnum = null; }
};

static bool list_has_str(List<String> *lst, String s) {
    for (int i = 0; i < lst.Count(); i++) {
        if (lst.Get(i) == s) return true;
    }
    return false;
}

static enum CXChildVisitResult pass1_visitor(CXCursor c, CXCursor parent, CXClientData data) {
    (void) parent;
    VisitState *st = (VisitState *) data;
    if (!cursor_in_scope(c, st.Mod)) return CXChildVisit_Continue;
    enum CXCursorKind k = clang_getCursorKind(c);

    if (k == CXCursor_Namespace) {
        return CXChildVisit_Recurse;
    }

    if ((k == CXCursor_ClassDecl || k == CXCursor_StructDecl) && clang_isCursorDefinition(c)) {
        String name = cx_str(clang_getCursorSpelling(c));
        if (name.Empty()) return CXChildVisit_Continue;
        String qn = cursor_qual_name(c);
        if (!st.Mod.AllowsClass(name, qn)) return CXChildVisit_Continue;
        if (st.Mod.FindClassByQual(qn) == null) {
            owned auto cls = new CppClass();
            cls.Name = name;
            cls.CppQualName = qn;
            cls.Namespace = cursor_namespace(c);
            cls.IsAbstract = clang_CXXRecord_isAbstract(c) != 0;
            cls.SizeBytes = clang_Type_getSizeOf(clang_getCursorType(c));
            st.Mod.Classes.Add(move cls);
        }
        /* Recurse so public nested enums (e.g. Button::Flags) are discovered. */
        return CXChildVisit_Recurse;
    }

    /* Type alias to a class template specialization (e.g. using Vector2i = Array<int32_t, 2>;) */
    if (k == CXCursor_TypeAliasDecl || k == CXCursor_TypedefDecl) {
        CXType ct = clang_getCanonicalType(clang_getCursorType(c));
        if (ct.kind == CXType_Record) {
            String name = cx_str(clang_getCursorSpelling(c));
            String qn = cursor_qual_name(c);
            if (!name.Empty() && st.Mod.AllowsClass(name, qn) && st.Mod.FindClassByQual(qn) == null) {
                String cs = strip_qualifiers(cx_str(clang_getTypeSpelling(ct)));
                owned auto cls = new CppClass();
                cls.Name = name;
                cls.CppQualName = qn;
                cls.CanonSpelling = cs;
                cls.Namespace = cursor_namespace(c);
                cls.IsTypeAlias = true;
                cls.SizeBytes = clang_Type_getSizeOf(ct);
                st.Mod.Classes.Add(move cls);
            }
        }
        return CXChildVisit_Continue;
    }

    if (k == CXCursor_EnumDecl && clang_isCursorDefinition(c)) {
        enum CX_CXXAccessSpecifier acc = clang_getCXXAccessSpecifier(c);
        if (acc != CX_CXXPublic && acc != CX_CXXInvalidAccessSpecifier) {
            return CXChildVisit_Continue;
        }
        String name = cx_str(clang_getCursorSpelling(c));
        if (name.Empty()) return CXChildVisit_Continue;
        String qn = cursor_qual_name(c);
        if (st.Mod.FindEnumByQual(qn) != null) return CXChildVisit_Continue;

        owned auto en = new CppEnum();
        en.Name = name;
        en.CppQualName = qn;
        en.Namespace = cursor_namespace(c);
        en.OwnerClass = cursor_owner_class(c);
        en.IsScoped = clang_EnumDecl_isScoped(c) != 0 || !en.OwnerClass.Empty();
        st.Mod.Enums.Add(move en);
        return CXChildVisit_Continue;
    }

    return CXChildVisit_Continue;
}

static enum CXChildVisitResult enum_visitor(CXCursor c, CXCursor parent, CXClientData data) {
    (void) parent;
    VisitState *st = (VisitState *) data;
    if (clang_getCursorKind(c) == CXCursor_EnumConstantDecl) {
        CppEnumVal ev;
        ev.Name = cx_str(clang_getCursorSpelling(c));
        ev.Value = clang_getEnumConstantDeclValue(c);
        st.CurEnum.Values.Add(ev);
    }
    return CXChildVisit_Continue;
}

static CppFunc *extract_func(CXCursor c, CppModule *mod, bool is_ctor, bool is_method) {
    auto fn = new CppFunc();
    fn.Name = cx_str(clang_getCursorSpelling(c));
    fn.CppQualName = cursor_qual_name(c);
    fn.Namespace = cursor_namespace(c);
    fn.IsCtor = is_ctor;

    if (is_method) {
        fn.IsStatic = clang_CXXMethod_isStatic(c) != 0;
        fn.IsConst = clang_CXXMethod_isConst(c) != 0;
        fn.IsVirtual = clang_CXXMethod_isVirtual(c) != 0;
        fn.IsPureVirtual = clang_CXXMethod_isPureVirtual(c) != 0;
    }

    bool ret_ok = true;
    if (is_ctor) {
        fn.RetType.Kind = TY_VOID;
        fn.RetType.CppSpelling = "void";
        fn.RetType.CyName = "void";
    } else {
        CXType rt = clang_getCursorResultType(c);
        fn.RetType = map_cx_type(rt, mod);
        /* Callbacks aren't supported as return types (only as parameters). */
        if (!fn.RetType.IsSupported() || fn.RetType.IsCallback()) {
            ret_ok = false;
            fn.SkipReason = "unsupported return type: " + cx_str(clang_getTypeSpelling(rt));
        }
    }

    int nargs = clang_Cursor_getNumArguments(c);
    int min_args = nargs;
    int max_sup = nargs;
    bool hit_unsup = false;

    for (int i = 0; i < nargs; i++) {
        CXCursor arg = clang_Cursor_getArgument(c, (unsigned) i);
        CXType at = clang_getCursorType(arg);
        CppParam p;
        p.Name = safe_param_name(cx_str(clang_getCursorSpelling(arg)), i);
        p.Type = map_cx_type(at, mod);
        p.HasDefault = parm_has_default_arg(arg);
        if (p.HasDefault && min_args == nargs) {
            min_args = i;
        }
        if (!p.Type.IsSupported() && !hit_unsup) {
            hit_unsup = true;
            max_sup = i;
            if (fn.SkipReason.Empty()) {
                fn.SkipReason = "unsupported param type: " + cx_str(clang_getTypeSpelling(at));
            }
        }
        fn.Params.Add(p);
    }

    fn.MinArgs = min_args;
    fn.MaxSupportedArgs = max_sup;
    /* Callable if return type is supported AND at least one valid prefix arity is supported! */
    fn.IsSupported = ret_ok && (min_args <= max_sup);
    return fn;
}

/* Recursively collect public ancestor base classes (handles CRTP like WidgetCRTP<Button> -> Widget -> Object). */
static void collect_bases_recursive(CXCursor cls_cursor, CppClass *target, List<String> *visited);

class BaseWalkState {
    CppClass *Target;
    List<String> *Visited;
    BaseWalkState() { Target = null; Visited = null; }
};

static enum CXChildVisitResult base_spec_visitor(CXCursor c, CXCursor parent, CXClientData data) {
    (void) parent;
    BaseWalkState *bs = (BaseWalkState *) data;
    if (clang_getCursorKind(c) == CXCursor_CXXBaseSpecifier) {
        if (clang_getCXXAccessSpecifier(c) == CX_CXXPublic) {
            CXType bt = clang_getCursorType(c);
            CXCursor bdecl = clang_getTypeDeclaration(clang_getCanonicalType(bt));
            if (!clang_Cursor_isNull(bdecl)) {
                String bqn = cursor_qual_name(bdecl);
                if (!bqn.Empty() && !list_has_str(bs.Visited, bqn)) {
                    bs.Visited.Add(bqn);
                    if (!list_has_str(&bs.Target.BaseQualNames, bqn)) {
                        bs.Target.BaseQualNames.Add(bqn);
                    }
                    collect_bases_recursive(bdecl, bs.Target, bs.Visited);
                }
            }
        }
    }
    return CXChildVisit_Continue;
}

static void collect_bases_recursive(CXCursor cls_cursor, CppClass *target, List<String> *visited) {
    /* Resolve forward declarations to their actual class definition so bases are visible. */
    CXCursor def = clang_getCursorDefinition(cls_cursor);
    if (!clang_Cursor_isNull(def)) cls_cursor = def;

    BaseWalkState bs;
    bs.Target = target;
    bs.Visited = visited;
    int before = target.BaseQualNames.Count();
    clang_visitChildren(cls_cursor, base_spec_visitor, &bs);
    /* For CRTP / class template specializations (e.g. WidgetCRTP<Button>),
       also inspect the primary ClassTemplate cursor to discover its base classes. */
    if (target.BaseQualNames.Count() == before) {
        CXCursor tmpl = clang_getSpecializedCursorTemplate(cls_cursor);
        if (!clang_Cursor_isNull(tmpl)) {
            CXCursor tdef = clang_getCursorDefinition(tmpl);
            if (!clang_Cursor_isNull(tdef)) tmpl = tdef;
            clang_visitChildren(tmpl, base_spec_visitor, &bs);
        }
    }
}

static enum CXChildVisitResult class_member_visitor(CXCursor c, CXCursor parent, CXClientData data) {
    (void) parent;
    VisitState *st = (VisitState *) data;
    enum CXCursorKind k = clang_getCursorKind(c);

    if (k == CXCursor_CXXBaseSpecifier) {
        if (clang_getCXXAccessSpecifier(c) == CX_CXXPublic) {
            CXType bt = clang_getCursorType(c);
            CXCursor bdecl = clang_getTypeDeclaration(clang_getCanonicalType(bt));
            if (!clang_Cursor_isNull(bdecl)) {
                List<String> visited;
                String bqn = cursor_qual_name(bdecl);
                if (!bqn.Empty()) {
                    visited.Add(bqn);
                    if (!list_has_str(&st.CurClass.BaseQualNames, bqn)) {
                        st.CurClass.BaseQualNames.Add(bqn);
                    }
                    collect_bases_recursive(bdecl, st.CurClass, &visited);
                }
            }
        }
        return CXChildVisit_Continue;
    }

    enum CX_CXXAccessSpecifier acc = clang_getCXXAccessSpecifier(c);

    if (k == CXCursor_Destructor) {
        if (clang_CXXMethod_isDeleted(c)) st.CurClass.HasDeletedDtor = true;
        if (acc != CX_CXXPublic && acc != CX_CXXInvalidAccessSpecifier) {
            st.CurClass.HasNonPublicDtor = true;
        }
        return CXChildVisit_Continue;
    }

    if (acc != CX_CXXPublic && acc != CX_CXXInvalidAccessSpecifier) {
        return CXChildVisit_Continue;
    }

    if (k == CXCursor_Constructor) {
        st.CurClass.HasUserCtor = true;
        if (clang_CXXMethod_isDeleted(c)) return CXChildVisit_Continue;
        if (clang_CXXConstructor_isCopyConstructor(c) || clang_CXXConstructor_isMoveConstructor(c)) {
            return CXChildVisit_Continue;
        }
        if (clang_Cursor_getNumArguments(c) == 0) st.CurClass.HasDefaultCtor = true;
        owned auto fn = extract_func(c, st.Mod, true, false);
        st.CurClass.Ctors.Add(move fn);
        return CXChildVisit_Continue;
    }

    if (k == CXCursor_CXXMethod) {
        if (clang_CXXMethod_isDeleted(c)) return CXChildVisit_Continue;
        String mname = cx_str(clang_getCursorSpelling(c));
        if (mname.StartsWith("operator") || mname.StartsWith("__") || st.Mod.IsMethodSkipped(mname)) {
            return CXChildVisit_Continue;
        }
        owned auto fn = extract_func(c, st.Mod, false, true);
        st.CurClass.Methods.Add(move fn);
        return CXChildVisit_Continue;
    }

    if (k == CXCursor_FieldDecl) {
        CXType ft = clang_getCursorType(c);
        CppType mt = map_cx_type(ft, st.Mod);
        if (mt.IsSupported() && !mt.IsClass() && !mt.IsCallback() && mt.Kind != TY_VOID) {
            CppField f;
            f.Name = cx_str(clang_getCursorSpelling(c));
            f.Type = mt;
            f.IsConst = mt.IsConst;
            st.CurClass.Fields.Add(f);
        }
        return CXChildVisit_Continue;
    }

    return CXChildVisit_Continue;
}

static enum CXChildVisitResult pass2_visitor(CXCursor c, CXCursor parent, CXClientData data) {
    (void) parent;
    VisitState *st = (VisitState *) data;
    if (!cursor_in_scope(c, st.Mod)) return CXChildVisit_Continue;
    enum CXCursorKind k = clang_getCursorKind(c);

    if (k == CXCursor_Namespace) {
        return CXChildVisit_Recurse;
    }

    if (k == CXCursor_EnumDecl && clang_isCursorDefinition(c)) {
        String qn = cursor_qual_name(c);
        CppEnum *en = st.Mod.FindEnumByQual(qn);
        if (en != null && en.Values.Count() == 0) {
            st.CurEnum = en;
            clang_visitChildren(c, enum_visitor, st);
            st.CurEnum = null;
        }
        return CXChildVisit_Continue;
    }

    if ((k == CXCursor_ClassDecl || k == CXCursor_StructDecl) && clang_isCursorDefinition(c)) {
        String qn = cursor_qual_name(c);
        CppClass *cls = st.Mod.FindClassByQual(qn);
        if (cls != null && !cls.MembersLoaded) {
            cls.MembersLoaded = true;
            st.CurClass = cls;
            clang_visitChildren(c, class_member_visitor, st);
            st.CurClass = null;
        }
        /* Recurse for nested enum definitions inside this class */
        return CXChildVisit_Recurse;
    }

    if (k == CXCursor_TypeAliasDecl || k == CXCursor_TypedefDecl) {
        String qn = cursor_qual_name(c);
        CppClass *cls = st.Mod.FindClassByQual(qn);
        if (cls != null && cls.IsTypeAlias && !cls.MembersLoaded) {
            cls.MembersLoaded = true;
            CXType ct = clang_getCanonicalType(clang_getCursorType(c));
            CXCursor rdecl = clang_getTypeDeclaration(ct);
            if (!clang_Cursor_isNull(rdecl)) {
                st.CurClass = cls;
                clang_visitChildren(rdecl, class_member_visitor, st);
                st.CurClass = null;
            }
        }
        return CXChildVisit_Continue;
    }

    if (k == CXCursor_FunctionDecl && st.Mod.IncludeFreeFuncs) {
        String fname = cx_str(clang_getCursorSpelling(c));
        if (fname.StartsWith("operator") || fname.StartsWith("__") ||
            fname == "main" || st.Mod.IsMethodSkipped(fname)) {
            return CXChildVisit_Continue;
        }
        owned auto fn = extract_func(c, st.Mod, false, false);
        st.Mod.Functions.Add(move fn);
        return CXChildVisit_Continue;
    }

    return CXChildVisit_Continue;
}

static bool class_has_method_name(CppClass *cls, String name) {
    for (int i = 0; i < cls.Methods.Count(); i++) {
        if (cls.Methods.Get(i).Name == name) return true;
    }
    return false;
}

/* Propagate intrusive ref-counting (inc_ref / dec_ref) and non-public dtor flags down hierarchies. */
static void analyze_class_hierarchy(CppModule *mod) {
    for (int i = 0; i < mod.Classes.Count(); i++) {
        CppClass *cls = mod.Classes.Get(i);
        if (class_has_method_name(cls, "inc_ref") && class_has_method_name(cls, "dec_ref")) {
            cls.UsesRefCount = true;
        }
    }
    for (int i = 0; i < mod.Classes.Count(); i++) {
        CppClass *cls = mod.Classes.Get(i);
        for (int bi = 0; bi < cls.BaseQualNames.Count(); bi++) {
            CppClass *base = mod.FindClassByQual(cls.BaseQualNames.Get(bi));
            if (base == null) continue;
            if (base.UsesRefCount) cls.UsesRefCount = true;
            if (base.HasNonPublicDtor && !cls.HasDeletedDtor) {
                /* Subclass inherits protected dtor unless it overrode with public dtor */
            }
        }
    }
}

/* Assign ClassyC names (nested enums get Owner_Name; collisions/ns-prefix get Ns_Name). */
static void assign_cy_names(CppModule *mod) {
    for (int i = 0; i < mod.Enums.Count(); i++) {
        CppEnum *en = mod.Enums.Get(i);
        if (!en.OwnerClass.Empty()) {
            en.CyName = en.OwnerClass + "_" + en.Name;
        } else if ((mod.UseNsPrefix || mod.HasCyNameCollision(en.Name)) && !en.Namespace.Empty()) {
            en.CyName = cpp_ident(en.CppQualName);
        } else {
            en.CyName = en.Name;
        }
    }
    for (int i = 0; i < mod.Classes.Count(); i++) {
        CppClass *cls = mod.Classes.Get(i);
        if ((mod.UseNsPrefix || mod.HasCyNameCollision(cls.Name)) && !cls.Namespace.Empty()) {
            cls.CyName = cpp_ident(cls.CppQualName);
        } else {
            cls.CyName = cls.Name;
        }
    }
}

/* Locate Clang's builtin resource directory (stddef.h, stdarg.h, etc.) so
   libclang works regardless of where the cpp2classyc binary is installed. */
static String detect_clang_resource_dir(void) {
    String ver = cx_str(clang_getClangVersion());
    int idx = ver.IndexOf("version ");
    if (idx >= 0) {
        String rest = ver.Substr(idx + 8, ver.Length() - (idx + 8));
        int dot = rest.IndexOf(".");
        if (dot > 0) {
            String major = rest.Substr(0, dot);
            String cands[3] = {
                "/usr/lib/clang/" + major,
                "/usr/lib64/clang/" + major,
                "/usr/lib/llvm-" + major + "/lib/clang/" + major
            };
            for (int i = 0; i < 3; i++) {
                if (File.IsDir(cands[i] + "/include")) return cands[i];
            }
        }
    }
    FILE *fp = popen("clang -print-resource-dir 2>/dev/null", "r");
    if (fp) {
        char buf[512];
        String out = "";
        if (fgets(buf, (int) sizeof(buf), fp)) out = ((String) buf).Trim();
        pclose(fp);
        if (!out.Empty() && File.IsDir(out + "/include")) return out;
    }
    return "";
}

/* Parse HEADER into MOD using extra CLANG_ARGS. Returns true on success. */
bool parse_cpp_header(String header, List<String> *clang_args, CppModule *mod) {
    CXIndex idx = clang_createIndex(0, 0);

    bool has_std = false;
    bool has_res = false;
    for (int i = 0; i < clang_args.Count(); i++) {
        String a = clang_args.Get(i);
        if (a.StartsWith("-std=")) has_std = true;
        if (a == "-resource-dir" || a.StartsWith("-resource-dir=")) has_res = true;
    }

    List<String> final_args;
    final_args.Add("-xc++");
    if (!has_std) final_args.Add("-std=c++17");
    if (!has_res) {
        String rdir = detect_clang_resource_dir();
        if (!rdir.Empty()) {
            final_args.Add("-resource-dir");
            final_args.Add(rdir);
        }
    }
    for (int i = 0; i < clang_args.Count(); i++) {
        final_args.Add(clang_args.Get(i));
    }

    int total = final_args.Count();
    const char **argv = (const char **) malloc(sizeof(const char *) * (size_t) total);
    for (int i = 0; i < total; i++) {
        argv[i] = (const char *) final_args.Get(i);
    }

    CXTranslationUnit tu = clang_parseTranslationUnit(
        idx, (const char *) header, argv, total, null, 0,
        CXTranslationUnit_SkipFunctionBodies);
    free(argv);

    if (!tu) {
        fprintf(stderr, "cpp2classyc: libclang failed to parse %s\n", (const char *) header);
        clang_disposeIndex(idx);
        return false;
    }

    unsigned ndiag = clang_getNumDiagnostics(tu);
    bool had_error = false;
    for (unsigned i = 0; i < ndiag; i++) {
        CXDiagnostic d = clang_getDiagnostic(tu, i);
        enum CXDiagnosticSeverity sev = clang_getDiagnosticSeverity(d);
        if (sev >= CXDiagnostic_Error) {
            String msg = cx_str(clang_formatDiagnostic(d, clang_defaultDiagnosticDisplayOptions()));
            fprintf(stderr, "cpp2classyc: %s\n", (const char *) msg);
            had_error = true;
        }
        clang_disposeDiagnostic(d);
    }

    if (had_error) {
        clang_disposeTranslationUnit(tu);
        clang_disposeIndex(idx);
        return false;
    }

    CXCursor root = clang_getTranslationUnitCursor(tu);
    VisitState st;
    st.Mod = mod;
    st.CurClass = null;
    st.CurEnum = null;

    /* Pass 1: discover classes, type-alias classes, and enums */
    clang_visitChildren(root, pass1_visitor, &st);
    assign_cy_names(mod);

    /* Pass 2: extract fields, bases, ctors, methods, enum values, free functions */
    clang_visitChildren(root, pass2_visitor, &st);
    analyze_class_hierarchy(mod);

    clang_disposeTranslationUnit(tu);
    clang_disposeIndex(idx);
    return true;
}

#endif /* CPP2CLASSYC_PARSER_H */
