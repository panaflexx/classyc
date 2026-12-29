#ifndef BUG079_PEER_H
#define BUG079_PEER_H

class PeerCounter {
    int Value;
    String Label;

    PeerCounter() {
        Value = 42;
        Label = f"peer-{Value}";
    }
};

extern PeerCounter g_peer;
int peer_static_value();
String peer_static_label();
int peer_side_effect_runs();
int peer_dict_port();

#endif
