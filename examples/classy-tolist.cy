#include <stdio.h>
#include "include/list.h"

int main() {
    int nums[] = { 1, 2, 3, 4, 5, 6 };

	auto nl = new List<int>(nums);
	defer delete nl;
}
