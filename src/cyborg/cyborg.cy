/* cyborg — ClassyC's project runner and build tool (newdocs/cyborg-design.md).

     cyborg init [name]                 scaffold cyproj.toml and src/main.cy
     cyborg run [opts] [file.cy] [-- args]   run with the JIT (--aot: build, then run)
     cyborg build [opts] [-o path]      incremental AOT build
     cyborg info [opts]                 the resolved project
     cyborg clean [--all]               remove .cyborg/build (--all: .cyborg)

   opts: --release, --profile NAME, -p MANIFEST, -v/--verbose, -j N, --force */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include "file.h"
#include "toml.h"
#include "proc.h"
#include "toolchain.h"
#include "manifest.h"
#include "build.h"

#define CYBORG_VERSION "0.1.0"

class Options {
    String Command;
    String Profile;
    String Manifest;      /* -p */
    String Output;        /* -o */
    String File;          /* single-file mode */
    String Name;          /* init */
    bool Aot;
    bool All;
    bool Force;
    int Jobs;
    List<String> ProgramArgs;

    Options() {
        Command = "";
        Profile = "debug";
        Manifest = "";
        Output = "";
        File = "";
        Name = "";
        Aot = false;
        All = false;
        Force = false;
        Jobs = 0;
    }
};

void usage(FILE *to) {
    fprintf(to,
        "cyborg " CYBORG_VERSION " — ClassyC project runner and build tool\n"
        "\n"
        "usage: cyborg <command> [options]\n"
        "\n"
        "  init [name]                  make cyproj.toml and src/main.cy here\n"
        "  run [file.cy] [-- args...]   run with the JIT (a file: no manifest needed)\n"
        "      --aot                    build a native binary, then run it\n"
        "  build [-o path]              incremental native build\n"
        "  info                         print the resolved project\n"
        "  clean [--all]                remove .cyborg/build (--all: all of .cyborg)\n"
        "\n"
        "options:\n"
        "  --release, --profile NAME    build profile (default: debug)\n"
        "  -p PATH                      the manifest (default: search upwards)\n"
        "  -j N                         parallel compiles (default: CPUs)\n"
        "  --force                      rebuild everything\n"
        "  -v, --verbose                print each command\n");
}

/* Parse ARGV into O; false (after a message) on a bad command line. */
bool parse_args(int argc, char **argv, Options *o) {
    if (argc < 2) return false;
    o.Command = argv[1];
    for (int i = 2; i < argc; i++) {
        String a = argv[i];
        if (a == "--") {
            for (int k = i + 1; k < argc; k++) o.ProgramArgs.Add((String) argv[k]);
            break;
        } else if (a == "--release") {
            o.Profile = "release";
        } else if (a == "--debug") {
            o.Profile = "debug";
        } else if (a == "--profile" || a == "-p" || a == "-o" || a == "-j") {
            if (i + 1 >= argc) {
                fprintf(stderr, "cyborg: %s needs a value\n", (const char *) a);
                return false;
            }
            String v = argv[++i];
            if (a == "--profile") o.Profile = v;
            else if (a == "-p") o.Manifest = v;
            else if (a == "-o") o.Output = v;
            else o.Jobs = atoi(v);
        } else if (a == "--aot") {
            o.Aot = true;
        } else if (a == "--all") {
            o.All = true;
        } else if (a == "--force") {
            o.Force = true;
        } else if (a == "-v" || a == "--verbose") {
            Proc.Verbose = true;
        } else if (a.StartsWith("-")) {
            fprintf(stderr, "cyborg: unknown option %s\n", (const char *) a);
            return false;
        } else if (o.Command == "init" && o.Name.Empty()) {
            o.Name = a;
        } else if (o.Command == "run" && o.File.Empty() && a.EndsWith(".cy")) {
            o.File = a;
        } else if (o.Command == "run") {
            /* the program's own arguments start here */
            for (int k = i; k < argc; k++) o.ProgramArgs.Add((String) argv[k]);
            break;
        } else {
            fprintf(stderr, "cyborg: unexpected argument %s\n", (const char *) a);
            return false;
        }
    }
    return true;
}

/* The project for O: the single file, -p, or the manifest found upwards. */
Project *load_project(Options *o) {
    if (!o.File.Empty()) {
        if (!File.IsFile(o.File)) throw new ProjectError(f"no such file: {o.File}");
        return Project.Single(o.File, o.Profile);
    }
    String path = o.Manifest;
    if (path.Empty()) path = Project.Find(".");
    if (path.Empty()) throw new ProjectError("no cyproj.toml or *.cyproj here or above (try `cyborg init`)");
    if (!File.IsFile(path)) throw new ProjectError(f"no such manifest: {path}");
    return Project.Load(path, o.Profile);
}

int cmd_init(Options *o) {
    String name = o.Name.Empty() ? Path.BaseName(Dir.Current()) : o.Name;
    if (File.Exists("cyproj.toml")) {
        fprintf(stderr, "cyborg: cyproj.toml already exists\n");
        return 1;
    }
    String manifest = f"name = \"{name}\"\nversion = \"0.1.0\"\n\n[compiler]\nwarn_copy = false\n\n[link]\nlibs = []\n";
    if (File.WriteText("cyproj.toml", manifest) != 0) {
        fprintf(stderr, "cyborg: can't write cyproj.toml: %s\n", strerror(errno));
        return 1;
    }
    printf("  created   cyproj.toml\n");
    if (!File.Exists("src/main.cy") && !File.Exists("main.cy")) {
        Dir.CreateAll("src");
        File.WriteText("src/main.cy", f"#include <stdio.h>\n\nint main(int argc, char **argv) {{\n    printf(\"hello from {name}\\n\");\n    return 0;\n}}\n");
        printf("  created   src/main.cy\n");
    }
    if (!File.Exists(".gitignore")) {
        File.WriteText(".gitignore", ".cyborg/\n");
        printf("  created   .gitignore\n");
    } else {
        String gi = File.ReadText(".gitignore");
        if (gi != null && !gi.Contains(".cyborg")) File.AppendText(".gitignore", gi.EndsWith("\n") || gi.Empty() ? ".cyborg/\n" : "\n.cyborg/\n");
    }
    printf("next: cyborg run\n");
    return 0;
}

int cmd_build(Options *o, Toolchain *tools, Project *p) {
    Builder b = Builder(p, tools);
    if (o.Jobs > 0) b.Width = o.Jobs;
    b.Force = o.Force;
    fprintf(stderr, "cyborg: building %s (%s)\n", (const char *) p.Name, (const char *) p.Profile);
    fflush(stdout);
    return b.Build(o.Output);
}

int cmd_run(Options *o, Toolchain *tools, Project *p) {
    if (p.IsLib()) {
        fprintf(stderr, "cyborg: %s is a library (kind = \"lib\"): build it, or run a project that depends on it\n",
                (const char *) p.Name);
        return 1;
    }
    if (o.Aot) {
        Builder b = Builder(p, tools);
        if (o.Jobs > 0) b.Width = o.Jobs;
        b.Force = o.Force;
        int rc = b.Build(o.Output);
        if (rc != 0) return rc;
        auto argv = List<String>();
        argv.Add(o.Output.Empty() ? p.OutputPath() : Path.Absolute(o.Output));
        for (String a in o.ProgramArgs) argv.Add(a);
        return Proc.Exec(&argv);
    }
    Builder b = Builder(p, tools);
    int rc = b.Steps(&p.PreBuild, "pre");
    if (rc != 0) return rc;
    auto argv = List<String>();
    argv.Add(tools.Classyc);
    auto flags = p.CompilerFlags();
    for (String f in flags) argv.Add(f);
    argv.Add("-I" + tools.IncludeDir);
    for (String s in p.Sources) argv.Add(Path.Join(p.Root, s));
    /* the JIT can't load a ClassyC library (it has no AOT runtime), so a
       dependency's sources are compiled along with the program */
    auto deps = p.AllDeps();
    for (Project *d in deps)
        for (String s in d.Sources) argv.Add(Path.Join(d.Root, s));
    /* the JIT loads libraries named with -L / -l */
    auto lf = p.LinkFlags();
    for (String f in lf) {
        /* libc, libm, libpthread and libdl are in the JIT's process already
           (and libm.so can be a linker script dlopen can't load) */
        if (f == "-lm" || f == "-lc" || f == "-lpthread" || f == "-ldl") continue;
        if (f.StartsWith("-l") || f.StartsWith("-L")) argv.Add(f);
    }
    argv.Add("-eg");
    for (String a in o.ProgramArgs) argv.Add(a);
    return Proc.Exec(&argv);
}

void print_list(const char *label, List<String> *items) {
    printf("  %-12s", label);
    if (items.Count() == 0) printf(" -");
    for (String s in items) printf(" %s", (const char *) Proc.Quote(s));
    printf("\n");
}

int cmd_info(Options *o, Toolchain *tools, Project *p) {
    printf("project     %s %s (%s%s)\n", (const char *) p.Name, (const char *) p.Version, (const char *) p.Kind,
           p.IsLib() ? (p.IsShared() ? ", shared" : ", static") : "");
    printf("  manifest    %s\n", p.ManifestPath.Empty() ? "(single file)" : (const char *) p.ManifestPath);
    printf("  root        %s\n", (const char *) p.Root);
    printf("  profile     %s: -O%d%s\n", (const char *) p.Profile, p.Opt, p.Debug ? " debug" : "");
    print_list("sources", &p.Sources);
    auto cf = p.CompilerFlags();
    print_list("cflags", &cf);
    auto lf = p.LinkFlags();
    print_list("ldflags", &lf);
    auto deps = p.AllDeps();
    auto dep_names = List<String>();
    for (Project *d in deps) dep_names.Add(d.Name + " (" + Path.Relative(d.Root, p.Root) + ", " + d.LibType + ")");
    print_list("deps", &dep_names);
    print_list("pre_build", &p.PreBuild);
    print_list("post_build", &p.PostBuild);
    printf("  output      %s\n", (const char *) p.OutputPath());
    printf("toolchain\n");
    printf("  classyc     %s\n", (const char *) tools.Classyc);
    printf("  b2obj       %s\n", (const char *) tools.B2obj);
    printf("  cc          %s\n", (const char *) tools.Cc);
    printf("  include     %s\n", (const char *) tools.IncludeDir);
    printf("  runtime     %s\n", (const char *) tools.RuntimeDir);
    return 0;
}

int cmd_clean(Options *o) {
    String path = o.Manifest.Empty() ? Project.Find(".") : o.Manifest;
    String root = path.Empty() ? Dir.Current() : Path.DirName(Path.Absolute(path));
    String target = Path.Join(root, o.All ? ".cyborg" : ".cyborg/build");
    if (!File.Exists(target)) return 0;
    printf("  remove    %s\n", (const char *) target);
    return Dir.RemoveAll(target) == 0 ? 0 : 1;
}

int main(int argc, char **argv) {
    Options o;
    if (argc >= 2 && (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0 || strcmp(argv[1], "help") == 0)) {
        usage(stdout);
        return 0;
    }
    if (argc >= 2 && (strcmp(argv[1], "--version") == 0 || strcmp(argv[1], "version") == 0)) {
        printf("cyborg %s\n", CYBORG_VERSION);
        return 0;
    }
    if (!parse_args(argc, argv, &o)) {
        usage(stderr);
        return 2;
    }
    if (o.Command == "init") return cmd_init(&o);
    if (o.Command == "clean") return cmd_clean(&o);
    if (o.Command != "run" && o.Command != "build" && o.Command != "info") {
        fprintf(stderr, "cyborg: unknown command %s\n", (const char *) o.Command);
        usage(stderr);
        return 2;
    }
    Toolchain tools = Toolchain((String) argv[0]);
    int rc = 1;
    try {
        Project *p = load_project(&o);
        defer delete p;
        if (o.Command == "build") rc = cmd_build(&o, &tools, p);
        else if (o.Command == "run") rc = cmd_run(&o, &tools, p);
        else rc = cmd_info(&o, &tools, p);
    } catch (TomlError e) {
        fprintf(stderr, "%s\n", (const char *) e.ToString());
        return 1;
    } catch (ProjectError e) {
        fprintf(stderr, "%s\n", (const char *) e.ToString());
        return 1;
    }
    return rc;
}
