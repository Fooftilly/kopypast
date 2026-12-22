/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

// When automatic backups save, and what, with a stand-in for the native
// BackupHistory.
TestCase {
    name: "AutoBackup"

    property double clock: 1000000

    QtObject {
        id: fakeHistory
        property var saved: []
        property string answer: "ok"
        function save(key, content, policy) {
            saved = saved.concat([{ key: key, content: content, policy: policy }])
            return { status: answer, id: "x" }
        }
    }

    Local.SnippetModel { id: local }
    Local.SnippetModel { id: shared }
    Local.BackupFormat { id: format }

    Local.AutoBackup {
        id: backup
        history: fakeHistory
        store: local
        libraryKey: "local-test"
        enabled: true
        now: function() { return clock }
    }

    function titles(entry) {
        const decoded = format.decode(entry.content)
        compare(decoded.status, "ok")
        verify(decoded.preserveIdentity)
        return JSON.parse(decoded.content).map(function(record) { return record.title })
    }

    function init() {
        clock = 1000000
        fakeHistory.answer = "ok"
        backup.enabled = true
        backup.store = local
        backup.libraryKey = "local-test"
        local.loadFromConfig(JSON.stringify([{ id: "a", title: "One", text: "body" }]))
        shared.loadFromConfig(JSON.stringify([{ id: "s", title: "Shared", text: "body" }]))
        backup.reset()
        fakeHistory.saved = []
    }

    function test_firstChangeSavesThePreviousState() {
        verify(local.append({ title: "Two", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved.length, 1)
        compare(fakeHistory.saved[0].key, "local-test")
        compare(titles(fakeHistory.saved[0]), ["One"])
        // The history throttles automatic saves across observers.
        compare(fakeHistory.saved[0].policy,
                { maxCount: 20, maxAgeDays: 30, maxBytes: 5 * 1024 * 1024, minInterval: 10 * 60 * 1000 })
    }

    function test_oneSnapshotPerBurst() {
        verify(local.append({ title: "Two", text: "body", category: "", tags: [] }))
        clock += 60 * 1000
        verify(local.append({ title: "Three", text: "body", category: "", tags: [] }))
        verify(local.remove(0))
        compare(fakeHistory.saved.length, 1)
        // After the interval, the next change saves the state before it.
        clock += 10 * 60 * 1000
        verify(local.remove(0))
        compare(fakeHistory.saved.length, 2)
        compare(titles(fakeHistory.saved[1]), ["Two", "Three"])
    }

    function test_clockSetBackSavesAgain() {
        clock += 24 * 60 * 60 * 1000
        verify(local.append({ title: "Two", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved.length, 1)
        clock -= 12 * 60 * 60 * 1000
        verify(local.append({ title: "Three", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved.length, 2)
        // The interval counts from there.
        clock += 60 * 1000
        verify(local.remove(0))
        compare(fakeHistory.saved.length, 2)
        clock += 10 * 60 * 1000
        verify(local.remove(0))
        compare(fakeHistory.saved.length, 3)
    }

    function test_usageAloneSavesNothing() {
        verify(local.recordUse("a"))
        clock += 60 * 60 * 1000
        verify(local.recordUse("a"))
        compare(fakeHistory.saved.length, 0)
        verify(local.setFavorite("a", true))
        compare(fakeHistory.saved.length, 1)
        // The saved state includes the usage recorded before the edit.
        compare(JSON.parse(format.decode(fakeHistory.saved[0].content).content)[0].usageCount, 2)
    }

    function test_disabledOrUnavailableSavesNothing() {
        backup.enabled = false
        verify(local.append({ title: "Two", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved.length, 0)
        backup.enabled = true
        backup.history = null
        verify(!backup.available)
        verify(local.append({ title: "Three", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved.length, 0)
        backup.history = fakeHistory
        // Tracking continued while saving was off.
        verify(local.remove(0))
        compare(titles(fakeHistory.saved[0]), ["One", "Two", "Three"])
    }

    function test_invalidConfigurationIsNeverSaved() {
        ignoreWarning("Invalid snippet configuration; changes are blocked")
        local.loadFromConfig("{broken")
        compare(fakeHistory.saved.length, 0)
        // Recovering valid data saves the last valid state, not the empty one.
        local.loadFromConfig(JSON.stringify([{ id: "b", title: "Recovered", text: "body" }]))
        compare(fakeHistory.saved.length, 1)
        compare(titles(fakeHistory.saved[0]), ["One"])
    }

    function test_emptyLibraryIsNotSaved() {
        local.loadFromConfig("[]")
        fakeHistory.saved = []
        backup.reset()
        verify(local.append({ title: "First", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved.length, 0)
    }

    function test_externalReloadSavesThePreviousState() {
        // Another widget changed the shared library, or settings were applied.
        local.loadFromConfig(JSON.stringify([{ id: "a", title: "Edited elsewhere", text: "body" }]))
        compare(titles(fakeHistory.saved[0]), ["One"])
    }

    function test_librariesKeepSeparateHistories() {
        backup.store = shared
        backup.libraryKey = "shared-work"
        compare(fakeHistory.saved.length, 0)
        verify(shared.append({ title: "More", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved.length, 1)
        compare(fakeHistory.saved[0].key, "shared-work")
        compare(titles(fakeHistory.saved[0]), ["Shared"])
        // Switching back starts fresh for that library, with no snapshot.
        backup.store = local
        backup.libraryKey = "local-test"
        compare(fakeHistory.saved.length, 1)
        verify(local.append({ title: "Two", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved[1].key, "local-test")
    }

    function test_failedSaveRetriesOnNextChange() {
        fakeHistory.answer = "write-failed"
        ignoreWarning("Kopypast: automatic backup failed: write-failed")
        verify(local.append({ title: "Two", text: "body", category: "", tags: [] }))
        compare(backup.lastStatus, "write-failed")
        fakeHistory.answer = "ok"
        verify(local.append({ title: "Three", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved.length, 2)
        compare(titles(fakeHistory.saved[1]), ["One", "Two"])
        compare(backup.lastStatus, "ok")
    }

    function test_throttledByAnotherObserver() {
        // Another widget saved this library moments ago.
        fakeHistory.answer = "throttled"
        verify(local.append({ title: "Two", text: "body", category: "", tags: [] }))
        compare(backup.lastStatus, "throttled")
        // Not a failure: the next change in this burst does not retry.
        fakeHistory.answer = "ok"
        verify(local.append({ title: "Three", text: "body", category: "", tags: [] }))
        compare(fakeHistory.saved.length, 1)
    }

    function test_saveCurrent() {
        verify(backup.saveCurrent())
        compare(titles(fakeHistory.saved[0]), ["One"])
        // An explicit save is not throttled.
        compare(fakeHistory.saved[0].policy.minInterval, undefined)
        backup.enabled = false
        verify(!backup.saveCurrent())
    }
}
