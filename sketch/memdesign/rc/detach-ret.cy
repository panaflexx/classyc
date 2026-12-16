#include <stdio.h>
String a (String k) { return detach (k + "=?"); }
String b (String k) { return k + "=?"; }
int main () {
  for (int i = 0; i < 5; i++) { String s = a ("x"); printf ("%s ", s); }
  printf ("\n");
  return 0;
}
