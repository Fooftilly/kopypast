/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick

// Copies the most recently used snippet of the active store again, for the
// global shortcut. It needs no popup: only a snippet with named fields asks
// for the popup, which then opens the fields dialog.
QtObject {
    id: copier

    // The active snippet store, with configurationValid, snippets and
    // recordUse(id).
    property var store: null
    // copyText(text) returning true on success, such as ClipboardWriter.
    property var clipboard: null
    // placeholderNames(text) and processVariables(text), such as VariableHandler.
    property var variables: null

    // The text reached the clipboard and the use was recorded.
    signal copied(string snippetId)
    // The snippet has named fields, so the popup has to ask for them.
    signal templateRequested(string snippetId)
    // No snippet was used yet, or the store cannot be read.
    signal nothingToCopy()

    // The last use this widget saw. A store that cannot be saved keeps the
    // old lastUsedAt although the text was copied or dropped.
    property var notedUse: null

    // Call after a copy or an accepted drop, once the store recorded it.
    function noteUse(snippetId) {
        notedUse = { id: snippetId, at: Date.now() }
    }

    // A note belongs to the library it was made in.
    function forgetUse() {
        notedUse = null
    }

    // The most recently used record, or null when none was used. A copy and
    // an accepted drop both count as a use. The noted use counts unless its
    // snippet is gone or the store has a newer one, from another widget.
    function lastUsed() {
        if (!store || !store.configurationValid || !store.snippets)
            return null
        var latest = null
        var noted = null
        for (let i = 0; i < store.snippets.length; i++) {
            const snippet = store.snippets[i]
            if (notedUse !== null && snippet.id === notedUse.id)
                noted = snippet
            if (typeof snippet.lastUsedAt !== "number")
                continue
            if (latest === null || snippet.lastUsedAt > latest.lastUsedAt)
                latest = snippet
        }
        if (noted !== null && (latest === null || notedUse.at >= latest.lastUsedAt))
            return noted
        return latest
    }

    // Returns "copied", "template", "none" or "failed".
    function trigger() {
        var snippet = lastUsed()
        if (!snippet || !variables) {
            nothingToCopy()
            return "none"
        }
        if (variables.placeholderNames(snippet.text).length > 0) {
            templateRequested(snippet.id)
            return "template"
        }
        if (!clipboard || !clipboard.copyText(variables.processVariables(snippet.text))) {
            console.warn("Kopypast: no clipboard helper is available")
            return "failed"
        }
        store.recordUse(snippet.id)
        noteUse(snippet.id)
        copied(snippet.id)
        return "copied"
    }
}
