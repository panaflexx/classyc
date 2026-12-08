/* oop-3d-trace-exc.cy — unhandled exception three calls deep (console demo).
 *   ./bin/classyc -g -I include sketch/oop-3d-trace-exc.cy -eg
 * Expect exit 1 and, on stderr:
 *   Unhandled ConfigError: relative path not allowed at sketch/oop-3d-trace-exc.cy:15
 *     at Loader.Load(Loader* this, char* path)  [oop-3d-trace-exc.cy:15]
 *     at parse_args(int n)  [oop-3d-trace-exc.cy:19]
 *     at main()  [oop-3d-trace-exc.cy:20]
 * Without -g: names only, and inlined calls have no frame.  AOT
 * (./classyc-aot.sh -g ...): names only, every frame.
 */
#include <stdio.h>
class ConfigError : Exception { ConfigError(String m) : base(m) { } };
class Loader {
    int Load(const char *path) {
        if (path[0] != '/') throw new ConfigError("relative path not allowed");
        return 1;
    }
};
int parse_args(int n) { Loader l; return l.Load("etc/app.conf") + n; }
int main() { printf("starting\n"); return parse_args(1); }
