#include "peer.h"

static int g_side_effect_count = 0;

class SideEffect {
    int Tag;
    String Note;

    SideEffect() {
        Tag = 7;
        Note = f"side-{Tag}";
        g_side_effect_count++;
    }
};

PeerCounter g_peer;
static PeerCounter s_peer;
static SideEffect s_untouched;
static dict s_cfg = {"port": 8080};

int peer_static_value() {
    return s_peer.Value;
}

String peer_static_label() {
    return s_peer.Label;
}

int peer_side_effect_runs() {
    return g_side_effect_count;
}

int peer_dict_port() {
    return (int) s_cfg["port"];
}
