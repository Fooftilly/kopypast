// SPDX-License-Identifier: GPL-3.0-or-later
// Known-bad fixture for the sanitizer build, never part of the module.
int main()
{
    int *value = new int(1);
    delete value;
    return *static_cast<volatile int *>(value); // read after delete
}
