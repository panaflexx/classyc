/* toml.h — TOML 1.0 reader and writer for ClassyC (header-only)
 *
 *   #include "toml.h"
 *
 *   TomlValue *doc = Toml.ParseFile("cyproj.toml");   // throws TomlError
 *   defer delete doc;
 *   String name = doc.GetString("name", "app");        // dotted paths
 *   long   opt  = doc.GetInt("compiler.opt", 0);
 *   bool   dbg  = doc.GetBool("profile.debug.debug", false);
 *   auto   libs = doc.GetStrings("link.libs");         // List<String>
 *   TomlValue *t = doc.Get("link");                    // null when absent
 *   for (auto key, v in t.Fields) ...                  // file order
 *   String text = doc.ToToml();                        // write it back
 *
 * A document is a tree of TomlValue.  A table owns its values (Fields, in
 * the order they appear); an array owns its items (Items).  Deleting the
 * root deletes everything.
 *
 * Supported: comments; bare, quoted and dotted keys; basic, literal and
 * multi-line strings with every escape; decimal, hex, octal and binary
 * integers with `_`; floats with exponents, inf and nan; booleans;
 * offset / local date-times, dates and times (kept as text: TomlDateTime);
 * arrays (any layout, trailing comma, comments); inline tables; [tables]
 * and [[arrays of tables]], with TOML's rules against defining a key or a
 * table twice.  Errors throw TomlError, whose message carries line:column.
 *
 * GetString / GetInt / GetBool / GetStrings take a dotted path ("a.b.c")
 * and a default.  A key that itself contains a dot can only be reached
 * with Get(key) one level at a time.
 */

#ifndef CLASSYC_TOML_H
#define CLASSYC_TOML_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <errno.h>
#include "list.h"
#include "map.h"

enum TomlKind { TomlString, TomlInt, TomlFloat, TomlBool, TomlDateTime, TomlArray, TomlTable };

class TomlError : Exception {
    int Row;       /* 1-based line in the document, 0 when unknown */
    int Column;    /* 1-based column (bytes) */
    String Source; /* the file, from Toml.ParseFile; "" for text */
    TomlError(String msg, int row, int col) : base(msg) { Row = row; Column = col; Source = ""; }
    /* "file:row:col: message", like a compiler diagnostic */
    override String ToString() {
        String where = Source.Empty() ? "" : Source + ":";
        if (Row > 0) return f"{where}{Row}:{Column}: {Message}";
        if (!where.Empty()) return f"{where} {Message}";
        return "TomlError: " + Message;
    }
};

/* Growable byte buffer the parser and writer build text in. */
class TomlBuf {
    char *Data;
    int Len;
    int Cap;
    TomlBuf() { Data = null; Len = 0; Cap = 0; }
    ~TomlBuf() { free(Data); }
    void Reserve(int extra) {
        if (Len + extra + 1 <= Cap) return;
        int c = Cap == 0 ? 64 : Cap;
        while (Len + extra + 1 > c) c = c * 2;
        char *p = (char *) realloc(Data, (size_t) c);
        if (!p) throw new RuntimeException("out of memory");
        Data = p;
        Cap = c;
    }
    void Push(char ch) { Reserve(1); Data[Len++] = ch; Data[Len] = 0; }
    void PushN(const char *s, int n) {
        if (n <= 0) return;
        Reserve(n);
        memcpy(Data + Len, s, (size_t) n);
        Len += n;
        Data[Len] = 0;
    }
    void PushStr(const char *s) { if (s) PushN(s, (int) strlen(s)); }
    /* Code point CP as UTF-8. */
    void PushUtf8(unsigned cp) {
        if (cp < 0x80) Push((char) cp);
        else if (cp < 0x800) { Push((char) (0xC0 | (cp >> 6))); Push((char) (0x80 | (cp & 0x3F))); }
        else if (cp < 0x10000) {
            Push((char) (0xE0 | (cp >> 12))); Push((char) (0x80 | ((cp >> 6) & 0x3F)));
            Push((char) (0x80 | (cp & 0x3F)));
        } else {
            Push((char) (0xF0 | (cp >> 18))); Push((char) (0x80 | ((cp >> 12) & 0x3F)));
            Push((char) (0x80 | ((cp >> 6) & 0x3F))); Push((char) (0x80 | (cp & 0x3F)));
        }
    }
    void Clear() { Len = 0; if (Data) Data[0] = 0; }
    String ToString() { return String.Copy(Data ? Data : "", Len); }
};

class TomlValue {
    TomlKind Kind;
    String Str;         /* TomlString, and the text of a TomlDateTime */
    long Int;
    double Float;
    bool Bool;
    int Line;           /* line where it was defined (0 when built in code) */
    List<owned TomlValue*> *Items;          /* TomlArray */
    Map<String, owned TomlValue*> *Fields;  /* TomlTable, in document order */
    /* parser bookkeeping */
    bool Explicit;      /* a [header] defined this table */
    bool Dotted;        /* created by a dotted key (a.b = 1) */
    bool Inline;        /* an inline table or array literal: closed */
    bool TableArray;    /* an array made by [[header]] */

    TomlValue(TomlKind kind) {
        Kind = kind;
        if (kind == TomlArray) Items = new List<owned TomlValue*>();
        if (kind == TomlTable) Fields = new Map<String, owned TomlValue*>();
    }
    ~TomlValue() { delete Items; delete Fields; }

    static TomlValue *NewString(String s) { TomlValue *v = new TomlValue(TomlString); v.Str = s; return v; }
    static TomlValue *NewInt(long n) { TomlValue *v = new TomlValue(TomlInt); v.Int = n; return v; }
    static TomlValue *NewFloat(double d) { TomlValue *v = new TomlValue(TomlFloat); v.Float = d; return v; }
    static TomlValue *NewBool(bool b) { TomlValue *v = new TomlValue(TomlBool); v.Bool = b; return v; }
    static TomlValue *NewArray() { return new TomlValue(TomlArray); }
    static TomlValue *NewTable() { return new TomlValue(TomlTable); }

    bool IsTable() { return Kind == TomlTable; }
    bool IsArray() { return Kind == TomlArray; }
    bool IsString() { return Kind == TomlString; }

    String TypeName() {
        switch (Kind) {
        case TomlString: return "string";
        case TomlInt: return "integer";
        case TomlFloat: return "float";
        case TomlBool: return "boolean";
        case TomlDateTime: return "date-time";
        case TomlArray: return "array";
        default: return "table";
        }
    }

    /* Number of items (array) or keys (table); 0 for a scalar. */
    int Count() {
        if (Kind == TomlArray) return Items.Count();
        if (Kind == TomlTable) return Fields.Count();
        return 0;
    }

    /* Item I of an array, or null. */
    TomlValue *At(int i) {
        if (Kind != TomlArray || i < 0 || i >= Items.Count()) return null;
        return Items[i];
    }

    /* The value of KEY in this table (one key, no dots), or null. */
    TomlValue *Key(String key) {
        if (Kind != TomlTable) return null;
        return Fields.GetOr(key, null);
    }

    bool Has(String key) { return Kind == TomlTable && Fields.ContainsKey(key); }

    /* Follow a dotted PATH ("link.linux.libs") through tables; null when
       any step is missing or not a table. */
    TomlValue *Get(String path) {
        TomlValue *cur = this;
        const char *p = path;
        while (cur != null && *p) {
            const char *dot = strchr(p, '.');
            int n = dot ? (int) (dot - p) : (int) strlen(p);
            String k = String.Copy(p, n);
            cur = cur.Key(k);
            p = dot ? dot + 1 : p + n;
        }
        return cur;
    }

    String GetString(String path, String def) {
        TomlValue *v = Get(path);
        if (v == null || (v.Kind != TomlString && v.Kind != TomlDateTime)) return def;
        return v.Str;
    }

    long GetInt(String path, long def) {
        TomlValue *v = Get(path);
        if (v == null) return def;
        if (v.Kind == TomlInt) return v.Int;
        if (v.Kind == TomlFloat) return (long) v.Float;
        return def;
    }

    double GetFloat(String path, double def) {
        TomlValue *v = Get(path);
        if (v == null) return def;
        if (v.Kind == TomlFloat) return v.Float;
        if (v.Kind == TomlInt) return (double) v.Int;
        return def;
    }

    bool GetBool(String path, bool def) {
        TomlValue *v = Get(path);
        if (v == null || v.Kind != TomlBool) return def;
        return v.Bool;
    }

    /* The strings of an array at PATH (non-string items are skipped); a
       single string gives a one-item list; missing gives an empty list. */
    List<String> GetStrings(String path) {
        auto out = List<String>();
        TomlValue *v = Get(path);
        if (v == null) return out;
        if (v.Kind == TomlString) { out.Add(v.Str); return out; }
        if (v.Kind != TomlArray) return out;
        for (int i = 0; i < v.Items.Count(); i++) {
            TomlValue *it = v.Items[i];
            if (it.Kind == TomlString) out.Add(it.Str);
        }
        return out;
    }

    /* Set KEY in this table to VAL (replacing and deleting an old value). */
    void Put(String key, owned TomlValue *val) {
        if (Kind != TomlTable) { delete val; throw new InvalidOperationException("Put on a non-table TOML value"); }
        Fields.Set(key, move val);
    }

    /* A deep copy (Line kept; parser bookkeeping reset). */
    TomlValue *Clone() {
        TomlValue *c = new TomlValue(Kind);
        c.Str = Str;
        c.Int = Int;
        c.Float = Float;
        c.Bool = Bool;
        c.Line = Line;
        if (Kind == TomlArray)
            for (int i = 0; i < Items.Count(); i++) c.Items.Add(Items[i].Clone());
        if (Kind == TomlTable)
            for (auto k, v in Fields) c.Fields.Set(k, v.Clone());
        return c;
    }

    /* Append VAL to this array. */
    void Append(owned TomlValue *val) {
        if (Kind != TomlArray) { delete val; throw new InvalidOperationException("Append on a non-array TOML value"); }
        Items.Add(move val);
    }

    /* ---- writer ---- */

    static bool BareKeyP(String k) {
        const char *p = k;
        if (!*p) return false;
        for (; *p; p++) {
            char c = *p;
            if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-'))
                return false;
        }
        return true;
    }

    static void QuoteTo(TomlBuf *b, String s) {
        b.Push('"');
        for (const unsigned char *p = (const unsigned char *) (const char *) s; p && *p; p++) {
            unsigned char c = *p;
            switch (c) {
            case '"': b.PushStr("\\\""); break;
            case '\\': b.PushStr("\\\\"); break;
            case '\n': b.PushStr("\\n"); break;
            case '\t': b.PushStr("\\t"); break;
            case '\r': b.PushStr("\\r"); break;
            case '\b': b.PushStr("\\b"); break;
            case '\f': b.PushStr("\\f"); break;
            default:
                if (c < 0x20 || c == 0x7F) {
                    char esc[8];
                    snprintf(esc, sizeof esc, "\\u%04X", c);
                    b.PushStr(esc);
                } else {
                    b.Push((char) c);
                }
            }
        }
        b.Push('"');
    }

    static void KeyTo(TomlBuf *b, String k) {
        if (BareKeyP(k)) b.PushStr(k);
        else QuoteTo(b, k);
    }

    /* True for a value written inline (anything but a table or an array
       of tables). */
    static bool InlineP(TomlValue *v) {
        if (v.Kind == TomlTable) return false;
        if (v.Kind != TomlArray || v.Items.Count() == 0) return true;
        for (int i = 0; i < v.Items.Count(); i++)
            if (v.Items[i].Kind != TomlTable) return true;
        return false;
    }

    static void InlineTo(TomlBuf *b, TomlValue *v) {
        switch (v.Kind) {
        case TomlString: QuoteTo(b, v.Str); break;
        case TomlDateTime: b.PushStr(v.Str); break;
        case TomlInt: { char n[32]; snprintf(n, sizeof n, "%ld", v.Int); b.PushStr(n); break; }
        case TomlFloat: {
            char n[64];
            if (isnan(v.Float)) strcpy(n, "nan");
            else if (isinf(v.Float)) strcpy(n, v.Float < 0 ? "-inf" : "inf");
            else {
                snprintf(n, sizeof n, "%.17g", v.Float);
                if (!strpbrk(n, ".eE")) strcat(n, ".0");
            }
            b.PushStr(n);
            break;
        }
        case TomlBool: b.PushStr(v.Bool ? "true" : "false"); break;
        case TomlArray:
            b.Push('[');
            for (int i = 0; i < v.Items.Count(); i++) {
                if (i) b.PushStr(", ");
                InlineTo(b, v.Items[i]);
            }
            b.Push(']');
            break;
        default:
            b.Push('{');
            int first = 1;
            for (auto k, item in v.Fields) {
                b.PushStr(first ? " " : ", ");
                first = 0;
                KeyTo(b, k);
                b.PushStr(" = ");
                InlineTo(b, item);
            }
            b.PushStr(first ? "}" : " }");
        }
    }

    /* Write table T whose dotted header is PREFIX ("" for the root). */
    static void TableTo(TomlBuf *b, TomlValue *t, String prefix) {
        for (auto k, v in t.Fields) {
            if (!InlineP(v)) continue;
            KeyTo(b, k);
            b.PushStr(" = ");
            InlineTo(b, v);
            b.Push('\n');
        }
        for (auto k, v in t.Fields) {
            if (InlineP(v)) continue;
            TomlBuf kb;
            KeyTo(&kb, k);
            String key = kb.ToString();
            String path = prefix.Empty() ? key : prefix + "." + key;
            if (v.Kind == TomlTable) {
                b.PushStr(b.Len > 0 ? "\n[" : "[");
                b.PushStr(path);
                b.PushStr("]\n");
                TableTo(b, v, path);
            } else {
                for (int i = 0; i < v.Items.Count(); i++) {
                    b.PushStr(b.Len > 0 ? "\n[[" : "[[");
                    b.PushStr(path);
                    b.PushStr("]]\n");
                    TableTo(b, v.Items[i], path);
                }
            }
        }
    }

    /* This value as TOML text: a table as a document, anything else as an
       inline value. */
    String ToToml() {
        TomlBuf b;
        if (Kind == TomlTable) TableTo(&b, this, "");
        else InlineTo(&b, this);
        return b.ToString();
    }
};

/* The parser.  Use Toml.Parse / Toml.ParseFile rather than this class. */
class TomlParser {
    const char *Src;
    int Pos;
    int Len;
    int Line;
    int LineStart;
    TomlValue *Root;
    TomlValue *Current;

    TomlParser(const char *src, int len) {
        Src = src;
        Len = len;
        Pos = 0;
        Line = 1;
        LineStart = 0;
    }

    void Fail(String msg) { throw new TomlError(msg, Line, Pos - LineStart + 1); }

    int Peek() { return Pos < Len ? (unsigned char) Src[Pos] : -1; }
    int PeekAt(int k) { return Pos + k < Len ? (unsigned char) Src[Pos + k] : -1; }
    bool AtP(const char *s) { int n = (int) strlen(s); return Pos + n <= Len && memcmp(Src + Pos, s, (size_t) n) == 0; }

    void NewLine() { Pos++; Line++; LineStart = Pos; }

    void SkipSpaces() { while (Peek() == ' ' || Peek() == '\t') Pos++; }

    void SkipComment() {
        if (Peek() != '#') return;
        while (Pos < Len && Src[Pos] != '\n') {
            int c = (unsigned char) Src[Pos];
            if ((c < 0x20 && c != '\t' && c != '\r') || c == 0x7F) Fail("control character in a comment");
            Pos++;
        }
    }

    /* At a line end (or the end): consume it.  Anything else is an error. */
    void EndOfLine() {
        SkipSpaces();
        SkipComment();
        if (Peek() == '\r' && PeekAt(1) == '\n') Pos++;
        if (Peek() == '\n') { NewLine(); return; }
        if (Pos >= Len) return;
        Fail("expected the end of the line");
    }

    /* Blank lines, comments and line ends, inside arrays. */
    void SkipBlank() {
        for (;;) {
            SkipSpaces();
            SkipComment();
            if (Peek() == '\r' && PeekAt(1) == '\n') Pos++;
            if (Peek() == '\n') { NewLine(); continue; }
            return;
        }
    }

    static bool BareChar(int c) {
        return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
    }

    static int HexValue(int c) {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    }

    void Escape(TomlBuf *b) {
        Pos++; /* the backslash */
        int c = Peek();
        int n = 0;
        switch (c) {
        case 'b': b.Push('\b'); Pos++; return;
        case 't': b.Push('\t'); Pos++; return;
        case 'n': b.Push('\n'); Pos++; return;
        case 'f': b.Push('\f'); Pos++; return;
        case 'r': b.Push('\r'); Pos++; return;
        case 'e': b.Push('\x1b'); Pos++; return;
        case '"': b.Push('"'); Pos++; return;
        case '\\': b.Push('\\'); Pos++; return;
        case 'u': n = 4; break;
        case 'U': n = 8; break;
        default: Fail("unknown escape in a string");
        }
        Pos++;
        unsigned cp = 0;
        for (int i = 0; i < n; i++) {
            int h = HexValue(Peek());
            if (h < 0) Fail("bad \\u escape");
            cp = cp * 16 + (unsigned) h;
            Pos++;
        }
        if (cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) Fail("escape is not a Unicode scalar value");
        b.PushUtf8(cp);
    }

    /* A string at Pos (any of the four forms). */
    String ParseString() {
        TomlBuf b;
        int quote = Peek();
        bool literal = quote == '\'';
        bool multi = PeekAt(1) == quote && PeekAt(2) == quote;
        if (multi) {
            Pos += 3;
            if (Peek() == '\r' && PeekAt(1) == '\n') Pos++;
            if (Peek() == '\n') NewLine(); /* a newline right after the opening is trimmed */
            for (;;) {
                if (Pos >= Len) Fail("unterminated multi-line string");
                int c = Peek();
                if (c == quote && PeekAt(1) == quote && PeekAt(2) == quote) {
                    /* up to two quotes may sit right before the closing three */
                    int extra = 0;
                    while (extra < 2 && PeekAt(3 + extra) == quote) extra++;
                    for (int i = 0; i < extra; i++) b.Push((char) quote);
                    Pos += 3 + extra;
                    break;
                }
                if (c == '\n') { b.Push('\n'); NewLine(); continue; }
                if (!literal && c == '\\') {
                    /* a line-ending backslash trims the newline and the
                       whitespace that follows */
                    int k = 1;
                    while (PeekAt(k) == ' ' || PeekAt(k) == '\t') k++;
                    if (PeekAt(k) == '\r' && PeekAt(k + 1) == '\n') k++;
                    if (PeekAt(k) == '\n') {
                        Pos += k;
                        for (;;) {
                            int d = Peek();
                            if (d == ' ' || d == '\t' || d == '\r') { Pos++; continue; }
                            if (d == '\n') { NewLine(); continue; }
                            break;
                        }
                        continue;
                    }
                    Escape(&b);
                    continue;
                }
                if ((c < 0x20 && c != '\t' && c != '\r') || c == 0x7F) Fail("control character in a string");
                b.Push((char) c);
                Pos++;
            }
            return b.ToString();
        }
        Pos++;
        for (;;) {
            int c = Peek();
            if (c < 0 || c == '\n') Fail("unterminated string");
            if (c == quote) { Pos++; break; }
            if (!literal && c == '\\') { Escape(&b); continue; }
            if ((c < 0x20 && c != '\t') || c == 0x7F) Fail("control character in a string");
            b.Push((char) c);
            Pos++;
        }
        return b.ToString();
    }

    /* One key part: bare or quoted. */
    String ParseKeyPart() {
        int c = Peek();
        if (c == '"' || c == '\'') {
            if (PeekAt(1) == c && PeekAt(2) == c) Fail("a key can't be a multi-line string");
            return ParseString();
        }
        int start = Pos;
        while (BareChar(Peek())) Pos++;
        if (Pos == start) Fail("expected a key");
        return String.Copy(Src + start, Pos - start);
    }

    /* A dotted key: parts separated by dots, spaces allowed around them. */
    List<String> ParseKey() {
        auto parts = List<String>();
        for (;;) {
            SkipSpaces();
            parts.Add(ParseKeyPart());
            SkipSpaces();
            if (Peek() != '.') break;
            Pos++;
        }
        return parts;
    }

    bool DigitP(int c) { return c >= '0' && c <= '9'; }

    /* A date, time or date-time at Pos, kept as text. */
    TomlValue *ParseDateTime() {
        int start = Pos;
        bool date = DigitP(PeekAt(0)) && DigitP(PeekAt(1)) && DigitP(PeekAt(2)) && DigitP(PeekAt(3)) && PeekAt(4) == '-';
        bool time = true;
        if (date) {
            Pos += 10;
            /* a space may stand for the T when a time follows */
            if ((Peek() == 'T' || Peek() == 't' || Peek() == ' ') && DigitP(PeekAt(1)) && DigitP(PeekAt(2)) && PeekAt(3) == ':')
                Pos++;
            else
                time = false;
        }
        if (time) {
            while (DigitP(Peek()) || Peek() == ':' || Peek() == '.') Pos++;
            if (Peek() == 'Z' || Peek() == 'z') Pos++;
            else if ((Peek() == '+' || Peek() == '-') && DigitP(PeekAt(1))) {
                Pos++;
                while (DigitP(Peek()) || Peek() == ':') Pos++;
            }
        }
        TomlValue *v = new TomlValue(TomlDateTime);
        v.Str = String.Copy(Src + start, Pos - start);
        return v;
    }

    /* An integer or float at Pos. */
    TomlValue *ParseNumber() {
        int start = Pos;
        TomlBuf digits;
        int c = Peek();
        if (c == '+' || c == '-') { digits.Push((char) c); Pos++; }
        if (AtP("inf") || AtP("nan")) {
            bool nan = Src[Pos] == 'n';
            Pos += 3;
            TomlValue *f = new TomlValue(TomlFloat);
            f.Float = nan ? NAN : (Src[start] == '-' ? -INFINITY : INFINITY);
            return f;
        }
        if (Peek() == '0' && (PeekAt(1) == 'x' || PeekAt(1) == 'o' || PeekAt(1) == 'b')) {
            if (digits.Len > 0) Fail("a sign isn't allowed on a hex, octal or binary integer");
            int radix = PeekAt(1) == 'x' ? 16 : PeekAt(1) == 'o' ? 8 : 2;
            Pos += 2;
            unsigned long n = 0;
            int count = 0;
            int prev_us = 1;
            for (;;) {
                int d = Peek();
                if (d == '_') {
                    if (prev_us) Fail("misplaced _ in a number");
                    prev_us = 1;
                    Pos++;
                    continue;
                }
                int h = HexValue(d);
                if (h < 0 || h >= radix) break;
                n = n * (unsigned long) radix + (unsigned long) h;
                count++;
                prev_us = 0;
                Pos++;
            }
            if (count == 0 || prev_us) Fail("bad integer");
            TomlValue *h = new TomlValue(TomlInt);
            h.Int = (long) n;
            return h;
        }
        bool is_float = false;
        int prev_us = 1;
        int ndigits = 0;
        int first_digit = Pos;
        for (;;) {
            int d = Peek();
            if (DigitP(d)) { digits.Push((char) d); prev_us = 0; ndigits++; Pos++; continue; }
            if (d == '_') {
                if (prev_us || !DigitP(PeekAt(1))) Fail("misplaced _ in a number");
                prev_us = 1;
                Pos++;
                continue;
            }
            if (d == '.' && !is_float && DigitP(PeekAt(1)) && ndigits > 0) {
                is_float = true;
                digits.Push('.');
                prev_us = 1;
                Pos++;
                continue;
            }
            if ((d == 'e' || d == 'E') && ndigits > 0) {
                is_float = true;
                digits.Push('e');
                Pos++;
                if (Peek() == '+' || Peek() == '-') { digits.Push((char) Peek()); Pos++; }
                if (!DigitP(Peek())) Fail("bad exponent");
                prev_us = 1;
                continue;
            }
            break;
        }
        if (ndigits == 0) Fail("expected a value");
        if (Src[first_digit] == '0' && ndigits > 1 && DigitP(Src[first_digit + 1])) Fail("leading zeros in a number");
        if (is_float) {
            double d = strtod(digits.Data, null);
            TomlValue *f = new TomlValue(TomlFloat);
            f.Float = d;
            return f;
        }
        errno = 0;
        long n = strtol(digits.Data, null, 10);
        if (errno == ERANGE) Fail("integer out of range");
        TomlValue *v = new TomlValue(TomlInt);
        v.Int = n;
        return v;
    }

    /* An array literal at Pos. */
    TomlValue *ParseArray() {
        TomlValue *arr = new TomlValue(TomlArray);
        arr.Inline = true;
        arr.Line = Line;
        try {
            Pos++; /* [ */
            for (;;) {
                SkipBlank();
                if (Peek() == ']') { Pos++; break; }
                arr.Items.Add(ParseValue());
                SkipBlank();
                if (Peek() == ',') { Pos++; continue; }
                if (Peek() == ']') { Pos++; break; }
                Fail("expected , or ] in an array");
            }
        } catch (Exception e) {
            delete arr;
            throw;
        }
        return arr;
    }

    TomlValue *ParseValue() {
        int c = Peek();
        int line = Line;
        TomlValue *v = null;
        if (c == '"' || c == '\'') {
            String str = ParseString(); /* may throw: allocate after */
            v = new TomlValue(TomlString);
            v.Str = str;
        } else if (c == '[') {
            v = ParseArray();
        } else if (c == '{') {
            v = ParseInlineTable();
        } else if (AtP("true") && !BareChar(PeekAt(4))) {
            v = new TomlValue(TomlBool);
            v.Bool = true;
            Pos += 4;
        } else if (AtP("false") && !BareChar(PeekAt(5))) {
            v = new TomlValue(TomlBool);
            Pos += 5;
        } else if (DigitP(c) && ((DigitP(PeekAt(1)) && PeekAt(2) == ':')
                                 || (DigitP(PeekAt(1)) && DigitP(PeekAt(2)) && DigitP(PeekAt(3)) && PeekAt(4) == '-'))) {
            v = ParseDateTime();
        } else if (DigitP(c) || c == '+' || c == '-' || AtP("inf") || AtP("nan")) {
            v = ParseNumber();
        } else {
            Fail("expected a value");
        }
        v.Line = line;
        return v;
    }

    /* Walk PARTS[0 .. n-1] from T, making tables for missing parts.  A part
       naming an array of tables continues in its last table. */
    TomlValue *Descend(TomlValue *t, List<String> *parts, int n, bool from_header) {
        for (int i = 0; i < n; i++) {
            String k = parts.Get(i);
            TomlValue *next = t.Key(k);
            if (next == null) {
                next = new TomlValue(TomlTable);
                next.Line = Line;
                next.Dotted = !from_header;
                t.Fields.Set(k, move next);
            } else if (next.Kind == TomlArray && next.TableArray && from_header) {
                next = next.Items[next.Items.Count() - 1];
            } else if (next.Kind != TomlTable) {
                Fail(f"`{k}` is already a {next.TypeName()}, not a table");
            } else if (next.Inline) {
                Fail(f"`{k}` is an inline table: it can't be extended");
            } else if (!from_header && next.Explicit) {
                Fail(f"`{k}` is a [table]: a dotted key can't add to it here");
            }
            t = next;
        }
        return t;
    }

    /* key = value, into table T. */
    void ParseKeyValue(TomlValue *t) {
        auto parts = ParseKey();
        SkipSpaces();
        if (Peek() != '=') Fail("expected = after a key");
        Pos++;
        SkipSpaces();
        TomlValue *owner = Descend(t, &parts, parts.Count() - 1, false);
        String last = parts.Get(parts.Count() - 1);
        if (owner.Has(last)) Fail(f"`{last}` is defined twice");
        TomlValue *v = ParseValue();
        owner.Fields.Set(last, move v);
    }

    /* An inline table at Pos. */
    TomlValue *ParseInlineTable() {
        TomlValue *t = new TomlValue(TomlTable);
        t.Line = Line;
        try {
            Pos++; /* { */
            SkipBlank();
            if (Peek() == '}') {
                Pos++;
            } else {
                for (;;) {
                    SkipBlank();
                    ParseKeyValue(t);
                    SkipBlank();
                    if (Peek() == ',') { Pos++; continue; }
                    if (Peek() == '}') { Pos++; break; }
                    Fail("expected , or } in an inline table");
                }
            }
        } catch (Exception e) {
            delete t;
            throw;
        }
        t.Inline = true;
        return t;
    }

    /* [header] or [[header]] at Pos. */
    void ParseHeader() {
        bool array = PeekAt(1) == '[';
        Pos += array ? 2 : 1;
        auto parts = ParseKey();
        SkipSpaces();
        if (array) {
            if (!AtP("]]")) Fail("expected ]] after a table name");
            Pos += 2;
        } else {
            if (Peek() != ']') Fail("expected ] after a table name");
            Pos++;
        }
        TomlValue *parent = Descend(Root, &parts, parts.Count() - 1, true);
        String last = parts.Get(parts.Count() - 1);
        TomlValue *cur = parent.Key(last);
        if (array) {
            if (cur == null) {
                TomlValue *arr = new TomlValue(TomlArray);
                arr.TableArray = true;
                arr.Line = Line;
                parent.Fields.Set(last, move arr);
                cur = arr;
            } else if (cur.Kind != TomlArray || !cur.TableArray) {
                Fail(f"`{last}` is already defined, not as an array of tables");
            }
            TomlValue *t = new TomlValue(TomlTable);
            t.Line = Line;
            t.Explicit = true;
            cur.Items.Add(move t);
            Current = t;
        } else {
            if (cur == null) {
                TomlValue *t = new TomlValue(TomlTable);
                t.Line = Line;
                parent.Fields.Set(last, move t);
                cur = t;
            } else if (cur.Kind != TomlTable || cur.Inline) {
                Fail(f"`{last}` is already defined as a {cur.TypeName()}");
            } else if (cur.Explicit || cur.Dotted) {
                Fail(f"table [{last}] is defined twice");
            }
            cur.Explicit = true;
            Current = cur;
        }
        EndOfLine();
    }

    /* The whole document. */
    TomlValue *ParseDocument() {
        Root = new TomlValue(TomlTable);
        Root.Line = 1;
        Current = Root;
        try {
            if (Len >= 3 && (unsigned char) Src[0] == 0xEF && (unsigned char) Src[1] == 0xBB && (unsigned char) Src[2] == 0xBF)
                Pos = LineStart = 3; /* BOM */
            for (;;) {
                SkipSpaces();
                SkipComment();
                if (Pos >= Len) break;
                int c = Peek();
                if (c == '\r' && PeekAt(1) == '\n') { Pos++; c = '\n'; }
                if (c == '\n') { NewLine(); continue; }
                if (c == '[') { ParseHeader(); continue; }
                ParseKeyValue(Current);
                EndOfLine();
            }
        } catch (Exception e) {
            delete Root;
            throw;
        }
        TomlValue *r = Root;
        Root = null;
        return r;
    }
};

/* Entry points. */
class Toml {
    /* Parse TOML TEXT.  Throws TomlError. */
    static TomlValue *Parse(String text) {
        const char *s = text;
        TomlParser p = TomlParser(s ? s : "", s ? (int) strlen(s) : 0);
        return p.ParseDocument();
    }

    /* Parse the file at PATH.  Throws TomlError, also when it can't be read
       (Row 0); the message names the file. */
    static TomlValue *ParseFile(String path) {
        FILE *fp = fopen(path, "rb");
        if (!fp) {
            TomlError *open_err = new TomlError((String) strerror(errno), 0, 0);
            open_err.Source = path;
            throw open_err;
        }
        TomlBuf b;
        char chunk[8192];
        size_t n;
        while ((n = fread(chunk, 1, sizeof chunk, fp)) > 0) b.PushN(chunk, (int) n);
        fclose(fp);
        TomlParser p = TomlParser(b.Data ? b.Data : "", b.Len);
        try {
            return p.ParseDocument();
        } catch (TomlError e) {
            TomlError *err = new TomlError(e.Message, e.Row, e.Column);
            err.Source = path;
            throw err;
        }
    }
};

#endif /* CLASSYC_TOML_H */
