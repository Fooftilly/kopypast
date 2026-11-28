// SPDX-License-Identifier: GPL-3.0-or-later
// Known-bad fixture for the sanitizer build, never part of the module.
#include <cstdlib>

int main(int argc, char **)
{
    volatile char *buffer = new char[8];
    buffer[8 + argc - 1] = 1; // one past the end
    int value = buffer[0];
    delete[] buffer;
    return value;
}
