/* cy_hash.h's SipHash against the reference: SipHash-2-4, key 00..0f,
   messages 00, 00 01, ..., 00..3f (the paper's vectors; first few and the
   15-byte one checked). */
#include <stdio.h>
#include <stdint.h>
#include "cy_hash.h"

int main () {
    unsigned char key[16], msg[64];
    uint64_t k0, k1;
    for (int i = 0; i < 16; i++) key[i] = (unsigned char) i;
    for (int i = 0; i < 64; i++) msg[i] = (unsigned char) i;
    memcpy (&k0, key, 8);
    memcpy (&k1, key + 8, 8);
    uint64_t want[4] = { 0x726fdb47dd0e0e31ULL, 0x74f839c593dc67fdULL,
                         0x0d6c8009d9a94f5aULL, 0x85676696d7fb7e2dULL };
    int bad = 0;
    for (int n = 0; n < 4; n++) {
        uint64_t h = cy_siphash (k0, k1, msg, n, 2, 4);
        if (h != want[n]) { printf ("len %d: %016llx want %016llx\n", n, (unsigned long long) h, (unsigned long long) want[n]); bad++; }
    }
    uint64_t h15 = cy_siphash (k0, k1, msg, 15, 2, 4);
    if (h15 != 0xa129ca6149be45e5ULL) { printf ("len 15: %016llx\n", (unsigned long long) h15); bad++; }
    cy_hash_key a = cy_hash_new_key (), b = cy_hash_new_key ();
    if (a.k0 == b.k0 && a.k1 == b.k1) { printf ("keys repeat\n"); bad++; }
    printf ("%s\n", bad ? "FAIL" : "siphash ok, keys distinct");
    return bad;
}
