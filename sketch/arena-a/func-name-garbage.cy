#include <stdio.h>
static void hw (void) { printf ("[%s] [%s]\n", __func__, __PRETTY_FUNCTION__); }
int main (void) { hw (); return 0; }
