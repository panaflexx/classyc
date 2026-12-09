/* Test 178: Arrays of class values on the stack, copied and sorted by hand */
#include <stdio.h>
#include <string.h>
class Rec { String Name; int K; };
int main() {
    Rec arr[64];
    for (int i = 0; i < 64; i++) { arr[i].Name = f"n{(i * 29) % 64}"; arr[i].K = (i * 29) % 64; }
    for (int i = 0; i < 64; i++)
        for (int j = i + 1; j < 64; j++)
            if (arr[j].K < arr[i].K) { Rec t = move arr[i]; arr[i] = move arr[j]; arr[j] = move t; }
    Rec copy[64];
    for (int i = 0; i < 64; i++) copy[i] = arr[i];
    copy[0].Name = "first";
    printf("%s %s %s %d\n", arr[0].Name, copy[0].Name, arr[63].Name, copy[63].K);
    return 0;
}
