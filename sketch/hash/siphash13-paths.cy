/* The unrolled / short-key paths of cy_hash_bytes agree with the generic
   cy_siphash (k, data, len, 1, 3) for every length 0..40. */
#include <stdio.h>
#include <stdint.h>
#include "cy_hash.h"
int main () {
    unsigned char msg[40];
    for (int i = 0; i < 40; i++) msg[i] = (unsigned char) (i * 37 + 11);
    cy_hash_key k = cy_hash_new_key ();
    int bad = 0;
    for (int n = 0; n <= 40; n++)
        if (cy_hash_bytes (&k, msg, n) != cy_siphash (k.k0, k.k1, msg, n, 1, 3)) { printf ("len %d differs\n", n); bad++; }
    printf ("%s\n", bad ? "FAIL" : "all lengths agree");
    return bad;
}
