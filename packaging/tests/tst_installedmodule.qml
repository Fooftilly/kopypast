/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import io.github.fooftilly.kopypast.fileio 1.0

// Runs without QML_IMPORT_PATH, so the module must be found where Qt
// looks for system QML modules. CI replaces @VERSION@ with the release.
TestCase {
    name: "InstalledModule"

    BackupFile { id: file }
    SharedLibrary { id: library }

    function test_discoveredFromSystemPath() {
        compare(ModuleInfo.version, "@VERSION@")
        compare(ModuleInfo.builtWithQt.split(".").slice(0, 2).join("."),
                ModuleInfo.runningQt.split(".").slice(0, 2).join("."))
        // Calls into the installed library, not only its QML registration.
        compare(file.read("").status, "invalid-path")
        compare(library.readSnapshot("missing-library").status, "missing")
    }
}
