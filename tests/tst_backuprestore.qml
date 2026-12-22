/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtTest
import "../package/contents/ui" as Local

TestCase {
    name: "BackupRestore"

    property var store

    Component {
        id: modelComponent
        Local.SnippetModel {}
    }

    function init() {
        store = createTemporaryObject(modelComponent, this)
        verify(store !== null)
        store.loadFromConfig('[{"title":"Existing","text":"Keep me","usageCount":3,"isNew":false}]')
    }

    function cleanup() {
        store = null
    }

    function test_rejectInvalidBackup_data() {
        return [
            { tag: "broken-json", content: "[", status: "invalid-format" },
            { tag: "not-array", content: "{}", status: "invalid-format" },
            { tag: "empty-array", content: "[]", status: "empty" },
            { tag: "null", content: "[null]", status: "invalid-record" },
            { tag: "numeric-title", content: '[{"title":123,"text":"text"}]', status: "invalid-record" },
            { tag: "object-text", content: '[{"title":"A","text":{}}]', status: "invalid-record" },
            { tag: "empty-title", content: '[{"title":"","text":"text"}]', status: "invalid-record" },
            { tag: "negative-count", content: '[{"title":"A","text":"text","usageCount":-1}]', status: "invalid-record" },
            { tag: "fractional-count", content: '[{"title":"A","text":"text","usageCount":1.5}]', status: "invalid-record" },
            { tag: "string-count", content: '[{"title":"A","text":"text","usageCount":"1"}]', status: "invalid-record" },
            { tag: "bad-id", content: '[{"title":"A","text":"text","id":12}]', status: "invalid-record" },
            { tag: "bad-flag", content: '[{"title":"A","text":"text","isNew":"false"}]', status: "invalid-record" },
            { tag: "invalid-last", content: '[{"title":"A","text":"valid"},null]', status: "invalid-record" }
        ]
    }

    function test_rejectInvalidBackup(data) {
        const before = store.configValue
        compare(store.restoreBackup(data.content, 50).status, data.status)
        compare(store.configValue, before)
        compare(store.count, 1)
        compare(store.get(0).title, "Existing")
    }

    function test_legacyAndMetadata() {
        const result = store.restoreBackup('[{"title":"A","text":"one"},{"title":"B","text":"two","usageCount":4,"isNew":true}]', 50)
        compare(result.status, "restored")
        compare(result.count, 2)
        compare(store.get(1).usageCount, 0)
        compare(store.get(1).isNew, false)
        compare(store.get(2).usageCount, 4)
        compare(store.get(2).isNew, true)
        compare(JSON.parse(store.configValue), store.snippets)
    }

    function test_duplicatesAndLimit() {
        const result = store.restoreBackup('[{"title":"Existing","text":"Keep me"},{"title":"A","text":"one"},{"title":"A","text":"one"},{"title":"B","text":"two"}]', 3)
        compare(result.status, "restored")
        compare(result.duplicates, 2)
        compare(result.count, 2)
        compare(store.count, 3)
        compare(store.get(1).title, "A")
        compare(store.get(2).title, "B")
    }

    function test_duplicatesWithinImportOnly() {
        store.loadFromConfig("[]")
        const result = store.restoreBackup('[{"title":"A","text":"one"},{"title":"A","text":"one"}]', 2)
        compare(result.status, "restored")
        compare(result.count, 1)
        compare(result.duplicates, 1)
        compare(store.count, 1)
        compare(store.get(0).title, "A")
    }

    function test_partialAndFull() {
        const result = store.restoreBackup('[{"title":"A","text":"one"},{"title":"B","text":"two"}]', 2)
        compare(result.status, "partial")
        compare(result.count, 1)
        const before = store.configValue
        compare(store.restoreBackup('[{"title":"B","text":"two"}]', 2).status, "limit")
        compare(store.configValue, before)
        compare(store.restoreBackup('[{"title":"A","text":"one"}]', 2).status, "duplicates")
        compare(store.configValue, before)
    }

    // A versioned backup of a snippet edited since, one unchanged and one
    // deleted since.
    readonly property string edited: '[{"id":"a","title":"New title","text":"edited"},{"id":"b","title":"Same","text":"same","usageCount":7}]'
    readonly property string backup: '[{"id":"a","title":"Old title","text":"old"},{"id":"b","title":"Same","text":"same"},{"id":"c","title":"Deleted","text":"gone"}]'

    function test_conflictNamesTheSnippets() {
        store.loadFromConfig(edited)
        const before = store.configValue
        const result = store.restoreBackup(backup, 50, true)
        compare(result.status, "id-conflict")
        compare(result.conflicts, ["New title"])
        compare(store.configValue, before)
    }

    function test_conflictSkipped() {
        store.loadFromConfig(edited)
        const result = store.restoreBackup(backup, 50, true, { conflicts: "skip" })
        compare(result.status, "restored")
        compare(result.count, 1)
        compare(result.duplicates, 1)
        compare(result.conflicts, ["New title"])
        compare(store.snippets.map(function(s) { return s.text }), ["edited", "same", "gone"])
        compare(store.get(1).usageCount, 7)
        compare(store.get(2).id, "c")
        // Nothing else is left to restore.
        compare(store.restoreBackup(backup, 50, true, { conflicts: "skip" }).status, "duplicates")
    }

    function test_conflictCopied() {
        store.loadFromConfig(edited)
        const result = store.restoreBackup(backup, 50, true, { conflicts: "copy", copySuffix: " (copy)" })
        compare(result.status, "restored")
        compare(result.count, 2)
        compare(store.get(0).title, "New title")
        compare(store.get(0).text, "edited")
        compare(store.get(2).title, "Old title (copy)")
        compare(store.get(2).text, "old")
        verify(store.get(2).id && store.get(2).id !== "a")
        compare(store.get(3).id, "c")
    }

    // A damaged record anywhere still refuses the whole backup.
    function test_conflictDoesNotHideInvalidRecord() {
        store.loadFromConfig(edited)
        const before = store.configValue
        compare(store.restoreBackup('[{"id":"a","title":"Old title","text":"old"},{"title":"No ID","text":"x"}]',
            50, true, { conflicts: "skip" }).status, "invalid-record")
        compare(store.configValue, before)
    }
}
