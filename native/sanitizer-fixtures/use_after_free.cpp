// SPDX-License-Identifier: GPL-3.0-or-later
// Known-bad fixture for the sanitizer build, never part of the module.
// The pointer is reloaded through a volatile global, so only the runtime
// check, not static analysis, sees the read after delete.
int *volatile slot = nullptr;

int main()
{
    slot = new int(1);
    delete slot;
    return *slot; // read after delete
}
