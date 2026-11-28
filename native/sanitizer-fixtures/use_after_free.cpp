// SPDX-License-Identifier: GPL-3.0-or-later
// Known-bad fixture for the sanitizer build, never part of the module.
// The delete goes through a function pointer read at run time, so only the
// runtime check, not static analysis, sees the read after it.
static void release(int *value)
{
    delete value;
}

void (*volatile releaser)(int *) = release;

int main()
{
    int *value = new int(1);
    releaser(value);
    return *value; // read after delete
}
