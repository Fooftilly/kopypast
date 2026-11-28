// SPDX-License-Identifier: GPL-3.0-or-later
// Known-bad fixture for the sanitizer build, never part of the module.
#include <climits>

int main(int argc, char **)
{
    volatile int value = INT_MAX;
    value = value + argc; // overflows for any argc >= 1
    return value == 0;
}
