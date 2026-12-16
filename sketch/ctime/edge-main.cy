#include <stdio.h>
#include "edge-crlf.h"
#include "edge-nonl.h"
#include "edge-empty.h"
int main() { printf("%d\n", crlf_val() + last_val()); return 0; }
