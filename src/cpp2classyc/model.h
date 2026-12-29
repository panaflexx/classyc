/* model.h — extracted C++ declaration model for cpp2classyc */

#ifndef CPP2CLASSYC_MODEL_H
#define CPP2CLASSYC_MODEL_H

#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include "list.h"

/* Growable string builder for fast code emission. */
class StrBuf {
    char *Data;
    long Len;
    long Cap;

    StrBuf() { Data = null; Len = 0; Cap = 0; }
    ~StrBuf() { free(Data); }

    void Reserve(long extra) {
        long need = Len + extra + 1;
        if (need <= Cap) return;
        long c = Cap == 0 ? 1024 : Cap;
        while (need > c) c *= 2;
        char *p = (char *) realloc(Data, (size_t) c);
        if (!p) throw new RuntimeException("StrBuf out of memory");
        Data = p;
        Cap = c;
    }

    void Append(String s) {
        if (!s.HasValue) return;
        const char *cs = (const char *) s;
        long n = (long) strlen(cs);
        if (n == 0) return;
        Reserve(n);
        memcpy(Data + Len, cs, (size_t) n);
        Len += n;
        Data[Len] = 0;
    }

    void Line(String s) {
        Append(s);
        Append("\n");
    }

    String ToString() {
        return String.Copy(Data ? Data : "", (int) Len);
    }
};

/* Normalized C++ type kinds understood by the shim & ClassyC emitter. */
enum CppTypeKind {
    TY_UNSUPPORTED = 0,
    TY_VOID,
    TY_BOOL,
    TY_CHAR,
    TY_SCHAR,
    TY_UCHAR,
    TY_SHORT,
    TY_USHORT,
    TY_INT,
    TY_UINT,
    TY_LONG,
    TY_ULONG,
    TY_LONGLONG,
    TY_ULONGLONG,
    TY_FLOAT,
    TY_DOUBLE,
    TY_CSTR,            /* const char * */
    TY_STD_STRING,      /* std::string / const std::string& */
    TY_STD_SV,          /* std::string_view */
    TY_ENUM,            /* enum or enum class (passed as int across C ABI) */
    TY_CLASS_VAL,       /* C++ class/struct by value */
    TY_CLASS_REF,       /* C++ class/struct by T& or const T& */
    TY_CLASS_PTR,       /* C++ class/struct by T* or const T* */
    TY_VOID_PTR,        /* void* / const void* */
    TY_FN_VOID,         /* std::function<void()> */
    TY_FN_BOOL,         /* std::function<void(bool)> */
    TY_FN_INT,          /* std::function<void(int)> */
    TY_FN_FLOAT,        /* std::function<void(float)> */
    TY_FN_DOUBLE,       /* std::function<void(double)> */
    TY_FN_STR,          /* std::function<void(const std::string&)> */
    TY_FN_STR_RET_BOOL  /* std::function<bool(const std::string&)> */
};

class CppType {
    int Kind;           /* CppTypeKind */
    String CppSpelling; /* Original / qualified C++ spelling (e.g. demo::Vec2) */
    String CyName;      /* Mapped ClassyC type name (e.g. Vec2, Color, int) */
    bool IsConst;

    CppType() {
        Kind = TY_UNSUPPORTED;
        CppSpelling = "";
        CyName = "";
        IsConst = false;
    }

    bool IsSupported() { return Kind != TY_UNSUPPORTED; }
    bool IsClass() { return Kind == TY_CLASS_VAL || Kind == TY_CLASS_REF || Kind == TY_CLASS_PTR; }
    bool IsCallback() {
        return Kind >= TY_FN_VOID && Kind <= TY_FN_STR_RET_BOOL;
    }
};

class CppParam {
    String Name;
    CppType Type;
    bool HasDefault;

    CppParam() { Name = ""; HasDefault = false; }
};

class CppFunc {
    String Name;
    String CppQualName;   /* e.g. demo::add or method name */
    String Namespace;     /* "" if global */
    CppType RetType;
    List<CppParam> Params;
    int MinArgs;          /* first param with a default arg (or Params.Count()) */
    int MaxSupportedArgs; /* prefix length of supported param types */
    bool IsStatic;
    bool IsConst;
    bool IsVirtual;
    bool IsPureVirtual;
    bool IsCtor;
    bool IsSupported;
    String SkipReason;

    CppFunc() {
        Name = "";
        CppQualName = "";
        Namespace = "";
        MinArgs = 0;
        MaxSupportedArgs = 0;
        IsStatic = false;
        IsConst = false;
        IsVirtual = false;
        IsPureVirtual = false;
        IsCtor = false;
        IsSupported = true;
        SkipReason = "";
    }
};

class CppField {
    String Name;
    CppType Type;
    bool IsConst;

    CppField() { Name = ""; IsConst = false; }
};

class CppEnumVal {
    String Name;
    long long Value;

    CppEnumVal() { Name = ""; Value = 0; }
};

class CppEnum {
    String Name;
    String CppQualName;
    String Namespace;
    String OwnerClass; /* non-empty if nested inside a class */
    String CyName;
    bool IsScoped;
    List<CppEnumVal> Values;

    CppEnum() {
        Name = "";
        CppQualName = "";
        Namespace = "";
        OwnerClass = "";
        CyName = "";
        IsScoped = false;
    }
};

class CppClass {
    String Name;
    String CppQualName;
    String CanonSpelling; /* e.g. nanogui::Array<int, 2> for type aliases */
    String Namespace;
    String CyName;
    bool IsAbstract;
    bool IsTypeAlias;
    bool HasUserCtor;
    bool HasDefaultCtor;
    bool HasDeletedDtor;
    bool HasNonPublicDtor;
    bool UsesRefCount;    /* intrusive inc_ref() / dec_ref() (e.g. nanogui::Object) */
    bool MembersLoaded;
    long long SizeBytes;
    List<String> BaseQualNames;
    List<CppField> Fields;
    List<owned CppFunc*> Ctors;
    List<owned CppFunc*> Methods;

    CppClass() {
        Name = "";
        CppQualName = "";
        CanonSpelling = "";
        Namespace = "";
        CyName = "";
        IsAbstract = false;
        IsTypeAlias = false;
        HasUserCtor = false;
        HasDefaultCtor = false;
        HasDeletedDtor = false;
        HasNonPublicDtor = false;
        UsesRefCount = false;
        MembersLoaded = false;
        SizeBytes = 0;
    }
};

class CppModule {
    String HeaderPath;
    String IncludeSpelling;
    String Prefix;
    bool UseNsPrefix;
    bool IncludeFreeFuncs;
    List<String> FilterDirs;
    List<String> OnlyClasses;
    List<String> SkipMethods;
    List<owned CppEnum*> Enums;
    List<owned CppClass*> Classes;
    List<owned CppFunc*> Functions;

    CppModule() {
        HeaderPath = "";
        IncludeSpelling = "";
        Prefix = "cpp";
        UseNsPrefix = false;
        IncludeFreeFuncs = true;
    }

    bool AllowsClass(String name, String qual) {
        if (OnlyClasses.Count() == 0) return true;
        for (int i = 0; i < OnlyClasses.Count(); i++) {
            String w = OnlyClasses.Get(i);
            if (w == name || w == qual) return true;
        }
        return false;
    }

    bool IsMethodSkipped(String name) {
        for (int i = 0; i < SkipMethods.Count(); i++) {
            if (SkipMethods.Get(i) == name) return true;
        }
        return false;
    }

    CppClass *FindClassByQual(String qual) {
        for (int i = 0; i < Classes.Count(); i++) {
            CppClass *c = Classes.Get(i);
            if (c.CppQualName == qual) return c;
        }
        return null;
    }

    CppClass *FindClassByCanon(String canon) {
        if (canon.Empty()) return null;
        for (int i = 0; i < Classes.Count(); i++) {
            CppClass *c = Classes.Get(i);
            if (c.CanonSpelling == canon || c.CppQualName == canon) return c;
        }
        return null;
    }

    CppEnum *FindEnumByQual(String qual) {
        for (int i = 0; i < Enums.Count(); i++) {
            CppEnum *e = Enums.Get(i);
            if (e.CppQualName == qual) return e;
        }
        return null;
    }

    bool HasCyNameCollision(String name) {
        int hits = 0;
        for (int i = 0; i < Classes.Count(); i++) {
            if (Classes.Get(i).Name == name) hits++;
        }
        for (int i = 0; i < Enums.Count(); i++) {
            if (Enums.Get(i).OwnerClass.Empty() && Enums.Get(i).Name == name) hits++;
        }
        return hits > 1;
    }
};

/* Sanitize a C++ qualified name (e.g. demo::Vec2) to a valid C identifier (demo_Vec2). */
String cpp_ident(String s) {
    if (!s.HasValue) return "";
    String r = s.Replace("::", "_");
    r = r.Replace(" ", "_");
    r = r.Replace("<", "_");
    r = r.Replace(">", "_");
    r = r.Replace(",", "_");
    r = r.Replace("*", "_ptr");
    r = r.Replace("&", "_ref");
    return r;
}

/* Avoid C/ClassyC keywords in identifiers (params, methods, fields). */
String safe_ident(String name) {
    if (!name.HasValue || name.Empty()) return "";
    if (name == "this" || name == "base" || name == "class" || name == "new" ||
        name == "delete" || name == "move" || name == "null" || name == "in" ||
        name == "is" || name == "as" || name == "owned" ||
        name == "defer" || name == "try" || name == "catch" || name == "finally" ||
        name == "throw" || name == "override" || name == "virtual" || name == "sealed" ||
        name == "abstract" || name == "interface" || name == "impl" || name == "String" ||
        name == "dict" || name == "auto" || name == "out" || name == "go" || name == "await" ||
        name == "default" || name == "switch" || name == "case" || name == "register" ||
        name == "extern" || name == "static" || name == "struct" || name == "union" ||
        name == "enum" || name == "typedef" || name == "sizeof" || name == "return" ||
        name == "signed" || name == "unsigned" || name == "short" || name == "long" ||
        name == "int" || name == "float" || name == "double" || name == "char" ||
        name == "void" || name == "bool" || name == "true" || name == "false") {
        return name + "_";
    }
    return name;
}

String safe_param_name(String name, int idx) {
    if (!name.HasValue || name.Empty()) return f"arg{idx}";
    return safe_ident(name);
}

#endif /* CPP2CLASSYC_MODEL_H */
