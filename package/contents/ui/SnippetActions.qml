/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick

// Copy and drag semantics of the popup, independent of its layout. Every
// operation names its record by ID in the active store, and a use is counted
// only after the text reached the clipboard or a drop was accepted.
QtObject {
    id: actions

    // The active snippet store, with configurationValid, indexOfId(id) and
    // recordUse(id).
    property var store: null
    // copyText(text) returning true on success, such as ClipboardWriter.
    property var clipboard: null
    // placeholderNames(text) and processVariables(text), such as VariableHandler.
    property var variables: null
    // cancelPending() and requestClose(), such as PopupCloseController.
    property var popupCloser: null
    property bool panel: false
    property bool pinned: false
    property bool clearSearchOnCopy: false
    // True while a dialog or menu owns the popup; copies and drags wait.
    property bool busy: false
    // True while a snippet is being dragged out of the popup.
    property bool dragging: false

    // Incremented on every library switch. A template opened for one
    // library must not copy or record use in another.
    property int libraryGeneration: 0
    property int templateGeneration: -1

    // A snippet with named fields needs their values first.
    signal templateRequested(string snippetId, string text, var names)
    // The text reached the clipboard. The copy stands even if the store
    // could not save the usage count, for example a read-only library.
    signal copied(string snippetId)
    // The text was copied or dropped, whether or not the store could save it.
    signal used(string snippetId)
    // The popup stays open, so it should show that the copy happened.
    signal copyConfirmed()
    signal clearSearchRequested()

    function libraryChanged() {
        libraryGeneration++
    }

    function copySnippet(snippet) {
        if (!snippet || busy || !variables)
            return false
        var names = variables.placeholderNames(snippet.text)
        if (names.length > 0) {
            if (popupCloser)
                popupCloser.cancelPending()
            templateGeneration = libraryGeneration
            templateRequested(snippet.id, snippet.text, names)
            return false
        }
        return copyResolvedSnippet(snippet.id, variables.processVariables(snippet.text))
    }

    // Text resolved by the template dialog, if its library is still active.
    function copyTemplateResult(snippetId, resolvedText) {
        if (templateGeneration !== libraryGeneration)
            return false
        return copyResolvedSnippet(snippetId, resolvedText)
    }

    function copyResolvedSnippet(snippetId, processedText) {
        if (!store || !store.configurationValid || store.indexOfId(snippetId) < 0)
            return false

        // Count a use and close only after the text reached the clipboard.
        if (!clipboard || !clipboard.copyText(processedText)) {
            console.warn("Kopypast: no clipboard helper is available")
            return false
        }
        store.recordUse(snippetId)
        used(snippetId)
        copied(snippetId)

        if (pinned || !panel)
            copyConfirmed()

        if (panel && !pinned) {
            if (popupCloser)
                popupCloser.requestClose()
        } else if (clearSearchOnCopy) {
            clearSearchRequested()
        }
        return true
    }

    // Text for dropping into another application. Template fields
    // need the dialog, so such snippets are copied rather than dragged.
    function dragText(snippet) {
        if (!snippet || busy || !variables || !store || !store.configurationValid)
            return null
        if (variables.placeholderNames(snippet.text).length > 0)
            return null
        return variables.processVariables(snippet.text)
    }

    // A pending close from an earlier copy must not collapse the popup
    // while the system drag runs.
    function dragStarted() {
        dragging = true
        if (popupCloser)
            popupCloser.cancelPending()
    }

    function dragEnded() {
        dragging = false
    }

    // Returns whether the use was recorded.
    function finishDrop(snippetId) {
        if (!store || !store.configurationValid || store.indexOfId(snippetId) < 0)
            return false
        var recorded = store.recordUse(snippetId)
        used(snippetId)
        if (panel && !pinned && popupCloser)
            popupCloser.requestClose()
        return recorded
    }
}
