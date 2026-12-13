#include <stdio.h>
int main() { String s3 = "hi"; String? s4 = s3; printf("%d %s\n", s4.HasValue, (char*)s4.Value); return 0; }
