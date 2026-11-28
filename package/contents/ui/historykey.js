/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
.pragma library

// History directory names. A shared library's history is shared by every
// widget that uses it; a widget's own snippets use its random local key.
function create() {
    return "local-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 10)
}

function forLibrary(sharedLibrary, localKey) {
    if (sharedLibrary !== "")
        return "shared-" + sharedLibrary
    return /^local-[a-z0-9-]{1,70}$/.test(localKey) ? localKey : ""
}
