/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

// Copy, template and drop semantics of the popup, without its layout.
TestCase {
    id: testCase
    name: "SnippetActions"

    Local.SnippetModel { id: store }
    Local.VariableHandler { id: variables; processingEnabled: true }
    Local.PopupCloseController {
        id: closer
        expanded: true
        panel: true
        delay: 0
    }

    QtObject {
        id: clipboard
        property bool works: true
        property var copies: []
        function copyText(text) {
            if (!works)
                return false
            copies = copies.concat([text])
            return true
        }
    }

    Local.SnippetActions {
        id: actions
        store: store
        clipboard: clipboard
        variables: variables
        popupCloser: closer
        panel: true
    }

    SignalSpy { id: closedSpy; target: closer; signalName: "closeRequested" }
    SignalSpy { id: confirmedSpy; target: actions; signalName: "copyConfirmed" }
    SignalSpy { id: clearSpy; target: actions; signalName: "clearSearchRequested" }
    SignalSpy { id: templateSpy; target: actions; signalName: "templateRequested" }
    SignalSpy { id: copiedSpy; target: actions; signalName: "copied" }

    Local.LastSnippetCopier {
        id: copier
        store: store
        clipboard: clipboard
        variables: variables
    }
    Connections {
        target: actions
        function onUsed(snippetId) { copier.noteUse(snippetId) }
    }

    function init() {
        store.loadFromConfig(JSON.stringify([
            { id: "plain", title: "Plain", text: "Hello" },
            { id: "named", title: "Named", text: "Dear {{NAME}}" },
            { id: "other", title: "Other", text: "Other" }
        ]))
        verify(store.configurationValid)
        store.beforeCommit = null
        copier.forgetUse()
        clipboard.works = true
        clipboard.copies = []
        closer.delay = 0
        closer.pinned = false
        closer.panel = true
        actions.panel = true
        actions.pinned = false
        actions.busy = false
        actions.clearSearchOnCopy = false
        closedSpy.clear()
        confirmedSpy.clear()
        clearSpy.clear()
        templateSpy.clear()
        copiedSpy.clear()
    }

    function usage(id) {
        return store.get(store.indexOfId(id)).usageCount
    }

    function test_copyCountsOnceAndClosesPanel() {
        verify(actions.copySnippet(store.get(0)))
        compare(clipboard.copies, ["Hello"])
        compare(usage("plain"), 1)
        compare(copiedSpy.count, 1)
        compare(copiedSpy.signalArguments[0][0], "plain")
        compare(closedSpy.count, 1)
        compare(confirmedSpy.count, 0)
    }

    function test_pinnedAndDesktopStayOpen() {
        actions.pinned = true
        closer.pinned = true
        actions.clearSearchOnCopy = true
        verify(actions.copySnippet(store.get(0)))
        compare(closedSpy.count, 0)
        compare(confirmedSpy.count, 1)
        compare(clearSpy.count, 1)

        actions.pinned = false
        actions.panel = false
        actions.clearSearchOnCopy = false
        verify(actions.copySnippet(store.get(0)))
        compare(confirmedSpy.count, 2)
        compare(clearSpy.count, 1)
        compare(usage("plain"), 2)
    }

    function test_failedCopyChangesNothing() {
        clipboard.works = false
        ignoreWarning("Kopypast: no clipboard helper is available")
        verify(!actions.copySnippet(store.get(0)))
        compare(usage("plain"), 0)
        compare(copiedSpy.count, 0)
        compare(closedSpy.count, 0)
        compare(confirmedSpy.count, 0)
    }

    function test_busyBlocksCopyAndDrag() {
        actions.busy = true
        verify(!actions.copySnippet(store.get(0)))
        compare(actions.dragText(store.get(0)), null)
        compare(clipboard.copies, [])
    }

    function test_templateNeedsFieldsAndItsLibrary() {
        closer.delay = 5000
        closer.requestClose()
        verify(closer.pending)
        verify(!actions.copySnippet(store.get(1)))
        verify(!closer.pending)
        compare(templateSpy.count, 1)
        compare(templateSpy.signalArguments[0][0], "named")
        compare(templateSpy.signalArguments[0][2], ["NAME"])
        compare(clipboard.copies, [])

        verify(actions.copyTemplateResult("named", "Dear Ana"))
        compare(clipboard.copies, ["Dear Ana"])
        compare(usage("named"), 1)

        // A template opened before a library switch must not copy.
        actions.copySnippet(store.get(1))
        actions.libraryChanged()
        verify(!actions.copyTemplateResult("named", "Dear Bo"))
        compare(clipboard.copies, ["Dear Ana"])
        compare(usage("named"), 1)
    }

    // A field name with a slash must not be copied or dragged unresolved.
    function test_slashFieldNeedsTemplate() {
        const snippet = { id: "plain", text: "Review PR in {{OWNER/REPOSITORY}}." }
        verify(!actions.copySnippet(snippet))
        compare(templateSpy.count, 1)
        compare(templateSpy.signalArguments[0][2], ["OWNER/REPOSITORY"])
        compare(actions.dragText(snippet), null)
        compare(clipboard.copies, [])
        compare(usage("plain"), 0)
    }

    function test_unknownOrRemovedRecord() {
        const removed = store.get(2)
        verify(store.remove(2))
        verify(!actions.copySnippet(removed))
        verify(!actions.finishDrop("other"))
        compare(clipboard.copies, [])
        compare(closedSpy.count, 0)
    }

    function test_dragTextAndDrop() {
        compare(actions.dragText(store.get(0)), "Hello")
        compare(actions.dragText(store.get(1)), null)
        compare(actions.dragText(null), null)
        // Dragging leaves the clipboard and usage alone until a drop.
        compare(clipboard.copies, [])
        compare(usage("plain"), 0)

        closer.delay = 5000
        closer.requestClose()
        actions.dragStarted()
        verify(actions.dragging)
        verify(!closer.pending)
        actions.dragEnded()
        verify(!actions.dragging)
        verify(actions.finishDrop("plain"))
        compare(usage("plain"), 1)
        verify(closer.pending)
        closer.cancelPending()

        actions.pinned = true
        verify(actions.finishDrop("plain"))
        compare(usage("plain"), 2)
        verify(!closer.pending)
        compare(clipboard.copies, [])
    }

    // The global shortcut repeats a copy or drop even if the store could not
    // save that use.
    function test_unsavedUseIsRepeated() {
        verify(actions.copySnippet(store.get(0)))
        store.beforeCommit = function(records) { return false }
        verify(actions.copySnippet(store.get(2)))
        compare(usage("other"), 0)
        compare(copier.trigger(), "copied")
        compare(clipboard.copies, ["Hello", "Other", "Other"])

        verify(!actions.finishDrop("plain"))
        compare(copier.trigger(), "copied")
        compare(clipboard.copies, ["Hello", "Other", "Other", "Hello"])

        // A failed copy is no use.
        clipboard.works = false
        ignoreWarning("Kopypast: no clipboard helper is available")
        verify(!actions.copySnippet(store.get(2)))
        compare(copier.lastUsed().id, "plain")
    }

    function test_invalidStoreBlocksEverything() {
        ignoreWarning("Invalid snippet configuration; changes are blocked")
        store.loadFromConfig("{broken")
        verify(!store.configurationValid)
        compare(actions.dragText({ id: "plain", text: "Hello" }), null)
        verify(!actions.copyResolvedSnippet("plain", "Hello"))
        verify(!actions.finishDrop("plain"))
        compare(clipboard.copies, [])
    }
}
