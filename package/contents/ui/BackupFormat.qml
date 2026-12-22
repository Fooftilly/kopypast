/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick

QtObject {
    readonly property string format: "io.github.fooftilly.kopypast"
    readonly property int version: 1

    function encode(snippets) {
        return escapeSpaces(JSON.stringify({
            format: format,
            version: version,
            snippets: snippets
        }, null, 2))
    }

    // Text fields turn no-break spaces into spaces, and the Unicode line and
    // paragraph separators into line breaks, which JSON does not allow in a
    // string. Escaped, they survive being shown, copied and pasted. In valid
    // JSON they occur only in strings, so this does not change the data.
    function escapeSpaces(json) {
        return json.replace(/[\u00a0\u2028\u2029]/g, function(character) {
            return "\\u" + character.charCodeAt(0).toString(16).padStart(4, "0")
        })
    }

    function decode(content) {
        var data
        try {
            data = JSON.parse(content)
        } catch (error) {
            return { status: "invalid-format" }
        }

        // Accept legacy array backups from this fork and the original widget.
        if (Array.isArray(data))
            return { status: "ok", content: content, preserveIdentity: false }
        if (!data || typeof data !== "object" || data.format !== format)
            return { status: "invalid-format" }
        if (!Number.isSafeInteger(data.version) || data.version < 1)
            return { status: "invalid-format" }
        if (data.version !== version)
            return { status: "unsupported-version" }
        if (!Array.isArray(data.snippets))
            return { status: "invalid-format" }
        // The model validates the complete record set before it mutates data.
        return { status: "ok", content: JSON.stringify(data.snippets), preserveIdentity: true }
    }
}
