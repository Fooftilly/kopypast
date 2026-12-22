/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

// The global shortcut that copies the most recently used snippet again.
TestCase {
    id: testCase
    name: "LastSnippetCopier"

    Local.SnippetModel { id: store }
    Local.VariableHandler { id: variables; processingEnabled: true }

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

    Local.LastSnippetCopier {
        id: copier
        store: store
        clipboard: clipboard
        variables: variables
    }

    SignalSpy { id: copiedSpy; target: copier; signalName: "copied" }
    SignalSpy { id: templateSpy; target: copier; signalName: "templateRequested" }
    SignalSpy { id: nothingSpy; target: copier; signalName: "nothingToCopy" }

    function load(records) {
        store.loadFromConfig(JSON.stringify(records))
        verify(store.configurationValid)
    }

    function init() {
        load([
            { id: "older", title: "Older", text: "Older text", lastUsedAt: 1000, usageCount: 1 },
            { id: "latest", title: "Latest", text: "Latest text", lastUsedAt: 3000, usageCount: 4 },
            { id: "never", title: "Never", text: "Never used" },
            { id: "middle", title: "Middle", text: "Middle text", lastUsedAt: 2000, usageCount: 2 }
        ])
        variables.processingEnabled = true
        clipboard.works = true
        clipboard.copies = []
        copier.store = store
        copier.clipboard = clipboard
        copier.variables = variables
        copier.forgetUse()
        copiedSpy.clear()
        templateSpy.clear()
        nothingSpy.clear()
    }

    function record(id) {
        return store.get(store.indexOfId(id))
    }

    function test_copiesTheMostRecentlyUsedSnippet() {
        compare(copier.lastUsed().id, "latest")
        compare(copier.trigger(), "copied")
        compare(clipboard.copies, ["Latest text"])
        compare(copiedSpy.count, 1)
        compare(copiedSpy.signalArguments[0][0], "latest")
        compare(templateSpy.count, 0)
        compare(nothingSpy.count, 0)
    }

    function test_recordsTheUseSoItStaysTheLatest() {
        var before = record("latest").lastUsedAt
        copier.trigger()
        compare(record("latest").usageCount, 5)
        verify(record("latest").lastUsedAt >= before)
        compare(record("older").usageCount, 1)
        compare(copier.trigger(), "copied")
        compare(clipboard.copies, ["Latest text", "Latest text"])
    }

    function test_followsTheSnippetUsedLastFromThePopup() {
        verify(store.recordUse("older"))
        compare(copier.lastUsed().id, "older")
        compare(copier.trigger(), "copied")
        compare(clipboard.copies, ["Older text"])
    }

    function test_neverUsedSnippetsAreNotCopied() {
        load([
            { id: "a", title: "A", text: "A" },
            { id: "b", title: "B", text: "B" }
        ])
        compare(copier.lastUsed(), null)
        compare(copier.trigger(), "none")
        compare(nothingSpy.count, 1)
        compare(clipboard.copies, [])
    }

    function test_emptyStore() {
        load([])
        compare(copier.trigger(), "none")
        compare(nothingSpy.count, 1)
    }

    function test_invalidStoreCopiesNothing() {
        store.loadFromConfig("not json")
        verify(!store.configurationValid)
        compare(copier.trigger(), "none")
        compare(nothingSpy.count, 1)
        compare(clipboard.copies, [])
    }

    function test_missingStore() {
        copier.store = null
        compare(copier.trigger(), "none")
        compare(nothingSpy.count, 1)
    }

    function test_variablesAreProcessed() {
        load([{ id: "year", title: "Year", text: "© {YEAR}", lastUsedAt: 5000 }])
        compare(copier.trigger(), "copied")
        compare(clipboard.copies, ["© " + new Date().getFullYear()])
    }

    function test_variablesStayLiteralWhenProcessingIsOff() {
        variables.processingEnabled = false
        load([{ id: "year", title: "Year", text: "© {YEAR} {{NAME}}", lastUsedAt: 5000 }])
        compare(copier.trigger(), "copied")
        compare(clipboard.copies, ["© {YEAR} {{NAME}}"])
    }

    function test_namedFieldsAskForThePopup() {
        load([
            { id: "plain", title: "Plain", text: "Plain", lastUsedAt: 1000, usageCount: 1 },
            { id: "named", title: "Named", text: "Dear {{NAME}}", lastUsedAt: 2000, usageCount: 1 }
        ])
        compare(copier.trigger(), "template")
        compare(templateSpy.count, 1)
        compare(templateSpy.signalArguments[0][0], "named")
        compare(clipboard.copies, [])
        // The use counts only once the dialog copies the filled-in text.
        compare(record("named").usageCount, 1)
        compare(copiedSpy.count, 0)
    }

    function test_failedClipboardRecordsNoUse() {
        clipboard.works = false
        ignoreWarning("Kopypast: no clipboard helper is available")
        compare(copier.trigger(), "failed")
        compare(record("latest").usageCount, 4)
        compare(copiedSpy.count, 0)
    }

    function test_missingClipboard() {
        copier.clipboard = null
        ignoreWarning("Kopypast: no clipboard helper is available")
        compare(copier.trigger(), "failed")
        compare(record("latest").usageCount, 4)
    }

    // A use the store could not save still counts for this widget.
    function test_unsavedUseIsTheLatest() {
        store.beforeCommit = function(records) { return false }
        verify(!store.recordUse("never"))
        copier.noteUse("never")
        compare(copier.lastUsed().id, "never")
        compare(copier.trigger(), "copied")
        compare(copier.trigger(), "copied")
        compare(clipboard.copies, ["Never used", "Never used"])
        compare(record("never").usageCount, 0)
        store.beforeCommit = null
        // Another library starts from its own saved uses.
        copier.forgetUse()
        compare(copier.lastUsed().id, "latest")
    }

    function test_deletedNotedSnippetFallsBack() {
        copier.noteUse("never")
        verify(store.remove(store.indexOfId("never")))
        compare(copier.lastUsed().id, "latest")
    }

    function test_newerSavedUseWinsOverTheNote() {
        copier.noteUse("never")
        const later = copier.notedUse.at + 1000
        load([
            { id: "never", title: "Never", text: "Never used" },
            { id: "remote", title: "Remote", text: "Used in another widget", lastUsedAt: later }
        ])
        compare(copier.lastUsed().id, "remote")
    }

    function test_readOnlyStoreStillCopies() {
        // A shared library that cannot be saved still lets the copy stand.
        var readOnly = {
            configurationValid: true,
            snippets: [{ id: "ro", title: "RO", text: "Read only", lastUsedAt: 10 }],
            recordUse: function(id) { return false }
        }
        copier.store = readOnly
        compare(copier.trigger(), "copied")
        compare(clipboard.copies, ["Read only"])
    }
}
