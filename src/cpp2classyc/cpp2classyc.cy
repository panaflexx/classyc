/* cpp2classyc — libclang-powered C++ to ClassyC binding generator.
 *
 * Parses a C++ header using libclang and emits:
 *   <out>_shim.cpp  — thin extern "C" bridge (mangling, RAII, std::string, callbacks, exceptions)
 *   <out>.cyh       — idiomatic ClassyC header with value-first RAII classes
 *
 * Usage:
 *   cpp2classyc <header.hpp> -o <out_prefix> [options] [-- <clang args...>]
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "file.h"
#include "model.h"
#include "parser.h"
#include "emit.h"

#define CPP2CLASSYC_VERSION "0.2.0"

static void usage(FILE *to) {
    fprintf(to,
        "cpp2classyc " CPP2CLASSYC_VERSION " — generate ClassyC bindings for C++ headers\n"
        "\n"
        "usage: cpp2classyc <header.hpp> -o <out_prefix> [options] [-- <clang args...>]\n"
        "\n"
        "options:\n"
        "  -o PREFIX            write PREFIX_shim.cpp and PREFIX.cyh\n"
        "  --prefix NAME        C shim symbol prefix (default: basename of PREFIX)\n"
        "  --include PATH       #include spelling used in shim.cpp (default: absolute header path)\n"
        "  --filter-dir DIR     also extract declarations from headers under DIR (repeatable)\n"
        "  --only-classes LIST  comma-separated class/struct names to bind\n"
        "  --skip-methods LIST  comma-separated method/function names to skip\n"
        "  --ns-prefix          always prefix class/enum names with their C++ namespace\n"
        "  --no-free-funcs      skip free / namespace functions\n"
        "  -I DIR               forward -I DIR to libclang\n"
        "  -D MACRO             forward -D MACRO to libclang\n"
        "  -h, --help           show this help\n");
}

static String sanitize_prefix(String s) {
    String r = s.Replace("-", "_").Replace(".", "_").Replace("/", "_");
    if (r.Empty()) return "cpp";
    return r;
}

int main(int argc, char **argv) {
    String header = "";
    String out_prefix = "";
    String sym_prefix = "";
    String inc_spell = "";
    bool ns_prefix = false;
    bool inc_free = true;
    List<String> filter_dirs;
    List<String> only_classes;
    List<String> skip_methods;
    List<String> clang_args;

    for (int i = 1; i < argc; i++) {
        String a = argv[i];
        if (a == "--") {
            for (int k = i + 1; k < argc; k++) clang_args.Add((String) argv[k]);
            break;
        } else if (a == "-h" || a == "--help") {
            usage(stdout);
            return 0;
        } else if (a == "--version") {
            printf("cpp2classyc %s\n", CPP2CLASSYC_VERSION);
            return 0;
        } else if (a == "-o" || a == "--prefix" || a == "--include" ||
                   a == "--filter-dir" || a == "--only-classes" || a == "--skip-methods") {
            if (i + 1 >= argc) {
                fprintf(stderr, "cpp2classyc: %s requires a value\n", (const char *) a);
                return 2;
            }
            String v = argv[++i];
            if (a == "-o") out_prefix = v;
            else if (a == "--prefix") sym_prefix = v;
            else if (a == "--include") inc_spell = v;
            else if (a == "--filter-dir") filter_dirs.Add(Path.Absolute(v));
            else if (a == "--only-classes") {
                List<String> *parts = v.Split(",");
                defer delete parts;
                for (int pi = 0; pi < parts.Count(); pi++) {
                    String tok = parts.Get(pi).Trim();
                    if (!tok.Empty()) only_classes.Add(tok);
                }
            } else {
                List<String> *parts = v.Split(",");
                defer delete parts;
                for (int pi = 0; pi < parts.Count(); pi++) {
                    String tok = parts.Get(pi).Trim();
                    if (!tok.Empty()) skip_methods.Add(tok);
                }
            }
        } else if (a == "-I" || a == "-D") {
            if (i + 1 >= argc) {
                fprintf(stderr, "cpp2classyc: %s requires a value\n", (const char *) a);
                return 2;
            }
            clang_args.Add(a + (String) argv[++i]);
        } else if (a.StartsWith("-I") || a.StartsWith("-D") || a.StartsWith("-std=")) {
            clang_args.Add(a);
        } else if (a == "--ns-prefix") {
            ns_prefix = true;
        } else if (a == "--no-free-funcs") {
            inc_free = false;
        } else if (a.StartsWith("-")) {
            fprintf(stderr, "cpp2classyc: unknown option %s\n", (const char *) a);
            return 2;
        } else if (header.Empty()) {
            header = a;
        } else {
            fprintf(stderr, "cpp2classyc: unexpected argument %s\n", (const char *) a);
            return 2;
        }
    }

    if (header.Empty() || out_prefix.Empty()) {
        usage(stderr);
        return 2;
    }

    if (!File.IsFile(header)) {
        fprintf(stderr, "cpp2classyc: header not found: %s\n", (const char *) header);
        return 1;
    }

    String abs_header = Path.Absolute(header);
    if (sym_prefix.Empty()) {
        sym_prefix = sanitize_prefix(Path.BaseName(out_prefix));
    }
    if (inc_spell.Empty()) {
        inc_spell = abs_header;
    }

    CppModule mod;
    mod.HeaderPath = abs_header;
    mod.IncludeSpelling = inc_spell;
    mod.Prefix = sym_prefix;
    mod.UseNsPrefix = ns_prefix;
    mod.IncludeFreeFuncs = inc_free;
    for (int i = 0; i < filter_dirs.Count(); i++) mod.FilterDirs.Add(filter_dirs.Get(i));
    for (int i = 0; i < only_classes.Count(); i++) mod.OnlyClasses.Add(only_classes.Get(i));
    for (int i = 0; i < skip_methods.Count(); i++) mod.SkipMethods.Add(skip_methods.Get(i));

    if (!parse_cpp_header(abs_header, &clang_args, &mod)) {
        return 1;
    }

    EmitResult gen = emit_bindings(&mod);

    String out_dir = Path.DirName(out_prefix);
    if (!out_dir.Empty() && out_dir != ".") {
        Dir.CreateAll(out_dir);
    }

    String shim_path = out_prefix + "_shim.cpp";
    String cyh_path = out_prefix + ".cyh";

    if (File.WriteText(shim_path, gen.Shim) != 0) {
        fprintf(stderr, "cpp2classyc: failed to write %s\n", (const char *) shim_path);
        return 1;
    }
    if (File.WriteText(cyh_path, gen.Cyh) != 0) {
        fprintf(stderr, "cpp2classyc: failed to write %s\n", (const char *) cyh_path);
        return 1;
    }

    printf("cpp2classyc: parsed %s (%d classes, %d enums, %d functions)\n",
           (const char *) Path.BaseName(header),
           mod.Classes.Count(), mod.Enums.Count(), mod.Functions.Count());
    printf("  -> %s\n  -> %s\n", (const char *) shim_path, (const char *) cyh_path);
    return 0;
}
