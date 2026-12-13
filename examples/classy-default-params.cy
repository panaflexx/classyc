// @expect: pass
/* classy-default-params.cy — full tour of default parameter values.
 *
 * Covers:
 *   1. Free functions with primitive, String, bool, Vec3f, nullable T?, and lambda defaults
 *   2. Forward-declared prototypes carrying defaults (definition omits them)
 *   3. Per-call default expression evaluation (only evaluated when omitted)
 *   4. Constructors: stack default-init (`T x;`), value `T(...)`, heap `new T(...)`
 *   5. Named constructor arguments filling omitted earlier defaulted parameters
 *   6. Instance methods, static methods, and generic class methods
 *   7. Virtual methods (static type's declared defaults apply, like C++/C#)
 *   8. Overload resolution (exact arity preferred over defaulted overload)
 *
 * Run:
 *   ./bin/classyc -I include examples/classy-default-params.cy -eg
 */

#include <stdio.h>
#include "vec.h"

/* 1. Forward declaration defines defaults; definition below omits them */
int clamp_int(int value, int lo = 0, int hi = 100);

int clamp_int(int value, int lo, int hi) {
    if (value < lo) return lo;
    if (value > hi) return hi;
    return value;
}

/* 2. Per-call default expression (re-evaluated each time the arg is omitted) */
static int g_seq = 0;
static int next_request_id() {
    g_seq++;
    return 1000 + g_seq;
}

String make_request(String route = "/ping", int req_id = next_request_id()) {
    return f"#{req_id} GET {route}";
}

/* 3. Rich default types: String, bool, Vec3f, nullable T?, and untyped lambda */
String format_url(String host = "127.0.0.1", int port = 8080, bool tls = false) {
    String scheme = tls ? "https" : "http";
    return f"{scheme}://{host}:{port}";
}

Vec3f spawn_pos(Vec3f origin = Vec3f(0.0f, 0.0f, 0.0f),
                Vec3f offset = Vec3f(0.0f, 1.5f, 0.0f),
                float scale = 1.0f) {
    return origin + offset * scale;
}

int retry_delay(int attempt, int? override_ms = null, int base_ms = 250) {
    return override_ms ?? (base_ms * attempt);
}

int transform_score(int raw, Func<int(int)> curve = x => x * 2 + 10) {
    return curve(raw);
}

/* 4. Constructors, named args, methods, statics, virtuals, overloads, generics */
class HttpClient {
    String Host;
    int Port;
    int TimeoutMs;
    bool Tls;

    HttpClient(String host = "localhost", int port = 8080,
               int timeout_ms = 3000, bool tls = false) {
        Host = host;
        Port = port;
        TimeoutMs = timeout_ms;
        Tls = tls;
    }

    String Fetch(String path = "/", int retries = 2) {
        String scheme = Tls ? "https" : "http";
        return f"{scheme}://{Host}:{Port}{path} (timeout={TimeoutMs}ms, retries={retries})";
    }

    static String UserAgent(String app = "classyc", int major = 1, int minor = 0) {
        return f"{app}/{major}.{minor}";
    }

    String ToString() {
        return f"{Host}:{Port} (tls={Tls}, timeout={TimeoutMs}ms)";
    }
};

class Logger {
    virtual String Format(String msg = "ok", int level = 1) {
        return f"[L{level}] {msg}";
    }
};

class JsonLogger : Logger {
    override String Format(String msg = "json-ok", int level = 3) {
        return f"{{\"level\":{level},\"msg\":\"{msg}\"}}";
    }
};

class Formatter {
    String Describe(int n) { return f"exact({n})"; }
    String Describe(int n, int width = 4) { return f"padded({n}, w={width})"; }
};

class Scaler<T> {
    T Base;
    Scaler(T b) { Base = b; }
    double Apply(double factor = 2.0, double bias = 0.5) {
        return (double) Base * factor + bias;
    }
};

int main() {
    printf("=== Default Parameter Values ===\n\n");

    // 1. Forward-declared function
    printf("1. Forward decl:   clamp(-5)=%d  clamp(50,10)=%d  clamp(50,10,40)=%d\n",
           clamp_int(-5), clamp_int(50, 10), clamp_int(50, 10, 40));

    // 2. Per-call default evaluation
    String r1 = make_request();
    String r2 = make_request("/users");
    String r3 = make_request("/health", 42); // does NOT call next_request_id()
    printf("2. Per-call eval:  %s | %s | %s  (evals=%d)\n", r1, r2, r3, g_seq);

    // 3. Rich default types
    printf("3. URL defaults:   %s | %s\n", format_url(), format_url("api.io", 443, true));
    Vec3f p0 = spawn_pos();
    Vec3f p1 = spawn_pos(Vec3f(10.0f, 0.0f, 0.0f), Vec3f(0.0f, 1.0f, 0.0f), 3.0f);
    printf("   Vec3f defaults: %s | %s\n", f"{p0}", f"{p1}");
    printf("   T? & lambda:    delay=%d/%d  score=%d/%d\n",
           retry_delay(3), retry_delay(3, 99),
           transform_score(5), transform_score(5, x => x * x));

    // 4 & 5. Constructors + stack auto-default + named args + methods + statics
    HttpClient c_default;                      // invokes all-defaulted ctor
    HttpClient c_custom = HttpClient("api.dev", 9000);
    HttpClient *c_named = new HttpClient(timeout_ms = 500, tls = true);
    defer delete c_named;
    printf("\n4. Constructors:\n");
    printf("   stack default:  %s\n", f"{c_default}");
    printf("   partial args:   %s\n", f"{c_custom}");
    printf("   named args:     %s\n", f"{c_named}");
    printf("   method:         %s\n", c_named.Fetch("/v1/items"));
    printf("   static:         %s | %s\n", HttpClient.UserAgent(), HttpClient.UserAgent("demo", 2, 4));

    // 6. Virtual calls use static type's defaults; direct derived calls use derived defaults
    Logger *poly = new JsonLogger();
    defer delete poly;
    JsonLogger *direct = new JsonLogger();
    defer delete direct;
    printf("\n5. Virtual dispatch:\n");
    printf("   via Logger*:     %s\n", poly.Format());
    printf("   via JsonLogger*: %s\n", direct.Format());

    // 7. Overload resolution: exact arity wins over defaulted
    Formatter fmt;
    printf("\n6. Overloads:      1-arg=%s  2-arg=%s\n",
           fmt.Describe(7), fmt.Describe(7, 8));

    // 8. Generic class method defaults
    Scaler<int> sc = Scaler<int>(10);
    printf("7. Generic class:  %.1f | %.1f | %.1f\n",
           sc.Apply(), sc.Apply(3.0), sc.Apply(3.0, 1.0));

    bool ok = true;
    ok = ok && (clamp_int(-5) == 0 && clamp_int(50, 10) == 50 && clamp_int(50, 10, 40) == 40);
    ok = ok && (r1 == "#1001 GET /ping" && r2 == "#1002 GET /users" && r3 == "#42 GET /health" && g_seq == 2);
    ok = ok && (p0 == Vec3f(0.0f, 1.5f, 0.0f) && p1 == Vec3f(10.0f, 3.0f, 0.0f));
    ok = ok && (retry_delay(3) == 750 && retry_delay(3, 99) == 99);
    ok = ok && (transform_score(5) == 20 && transform_score(5, x => x * x) == 25);
    ok = ok && (c_default.Host == "localhost" && c_default.Port == 8080);
    ok = ok && (c_named.Host == "localhost" && c_named.TimeoutMs == 500 && c_named.Tls);
    ok = ok && (poly.Format() == "{\"level\":1,\"msg\":\"ok\"}");
    ok = ok && (direct.Format() == "{\"level\":3,\"msg\":\"json-ok\"}");
    ok = ok && (fmt.Describe(7) == "exact(7)" && fmt.Describe(7, 8) == "padded(7, w=8)");
    ok = ok && (sc.Apply() == 20.5 && sc.Apply(3.0) == 30.5 && sc.Apply(3.0, 1.0) == 31.0);

    printf("\nAll default-parameter checks: %s\n", ok ? "PASS" : "FAIL");
    return ok ? 0 : 1;
}
