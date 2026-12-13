#include <stdio.h>
#include <stddef.h>
int main() {
  int? a = 0;  int? b = NULL;  int? c = null;  int? d = (void*)0;
  printf("0:%d NULL:%d null:%d (void*)0:%d\n", a.HasValue, b.HasValue, c.HasValue, d.HasValue);
  String? s1 = null; String? s2 = ""; String s3 = null;
  printf("s1:%d s2:%d s3==\"\":%d\n", s1.HasValue, s2.HasValue, s3 == "");
  String? s4 = s3;
  printf("s4 (from null String):%d\n", s4.HasValue);
  int? e = 5;

  int? f = 0;

  return 0;
}
