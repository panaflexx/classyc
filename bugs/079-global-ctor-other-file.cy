/* CY-FLAGS: -I bugs/079-support bugs/079-support/peer.cy
 * bugs/079: file-scope constructors and dict initializers in non-main files
 * did not run.  gen_finish_global_ctors() previously bailed out when the
 * module had no `main`, leaving file-scope objects in secondary .cy files
 * zeroed.  Now every TU emits a module-local __classyc_static_init_<seq>
 * placed in .init_array / __mod_init_func for AOT and invoked before main()
 * by the JIT/interpreter driver.  CY_MEM_STATS=check also verifies that
 * owned Strings constructed in those globals are freed at exit. */
#include <stdio.h>
#include "peer.h"

class MainGlobal {
    int Ready;
    String Name;

    MainGlobal() {
        Ready = 99;
        Name = f"main-{Ready}";
    }
};

extern MainGlobal g_late;

int main() {
    int ok = 1;
    if (g_peer.Value != 42 || g_peer.Label != "peer-42") {
        printf("FAIL g_peer: %d / %s\n", g_peer.Value, (const char *) g_peer.Label);
        ok = 0;
    }
    if (peer_static_value() != 42 || peer_static_label() != "peer-42") {
        printf("FAIL s_peer: %d / %s\n", peer_static_value(), (const char *) peer_static_label());
        ok = 0;
    }
    if (peer_side_effect_runs() != 1) {
        printf("FAIL s_untouched: %d\n", peer_side_effect_runs());
        ok = 0;
    }
    if (peer_dict_port() != 8080) {
        printf("FAIL s_cfg: %d\n", peer_dict_port());
        ok = 0;
    }
    if (g_late.Ready != 99 || g_late.Name != "main-99") {
        printf("FAIL g_late: %d / %s\n", g_late.Ready, (const char *) g_late.Name);
        ok = 0;
    }
    if (ok) printf("ok: peer=%d static=%d side=%d port=%d late=%d\n",
                   g_peer.Value, peer_static_value(), peer_side_effect_runs(),
                   peer_dict_port(), g_late.Ready);
    return ok ? 0 : 1;
}

MainGlobal g_late;
