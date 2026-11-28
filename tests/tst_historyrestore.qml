/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local
import "../package/contents/ui/historykey.js" as HistoryKey

// Replacing a library with a history snapshot, and history directory names.
TestCase {
    name: "HistoryRestore"

    Local.SnippetModel { id: store }
    Local.BackupFormat { id: format }

    function init() {
        store.enforceLocalConfigBudget = false
        store.loadFromConfig(JSON.stringify([
            { id: "a", title: "Current", text: "body" },
            { id: "b", title: "Other", text: "body" }
        ]))
        verify(store.configurationValid)
    }

    function snapshot(records) {
        return format.decode(format.encode(records)).content
    }

    function test_replaceKeepsIdentityAndStatistics() {
        const records = [
            { id: "old", title: "Old", text: "body", usageCount: 4, favorite: true, createdAt: 10, lastUsedAt: 20,
              category: "Work", tags: ["Git"] },
            { id: "a", title: "Previous title", text: "body" }
        ]
        compare(store.replaceFromBackup(snapshot(records), 100), { status: "replaced", count: 2 })
        compare(store.count, 2)
        compare(store.get(0).id, "old")
        compare(store.get(0).usageCount, 4)
        compare(store.get(0).favorite, true)
        compare(store.get(0).tags, ["Git"])
        compare(store.get(1).title, "Previous title")
    }

    function test_prepareChangesNothingUntilCommitted() {
        const before = store.configValue
        const prepared = store.prepareBackupReplacement(snapshot([{ id: "x", title: "One", text: "body" }]), 100)
        compare(prepared.status, "ok")
        compare(store.configValue, before)
        compare(store.commitBackupReplacement(prepared), { status: "replaced", count: 1 })
        compare(store.get(0).id, "x")
        compare(store.commitBackupReplacement({ status: "limit" }).status, "invalid-format")
        compare(store.count, 1)
    }

    function test_prepareRejectsWhatCommitWould() {
        compare(store.prepareBackupReplacement(JSON.stringify([{ id: "x", title: "", text: "body" }]), 100).status,
                "invalid-record")
        compare(store.prepareBackupReplacement(JSON.stringify([
            { id: "x", title: "One", text: "body" }, { id: "x", title: "Two", text: "body" }]), 100).status,
                "invalid-record")
        compare(store.prepareBackupReplacement(snapshot([
            { id: "x", title: "One", text: "body" }, { id: "y", title: "Two", text: "body" }]), 1).status, "limit")
        store.enforceLocalConfigBudget = true
        compare(store.prepareBackupReplacement(snapshot([{ id: "x", title: "One", text: "x".repeat(1100000) }]), 100).status,
                "write-failed")
        store.enforceLocalConfigBudget = false
    }

    function test_invalidSnapshotsChangeNothing() {
        const before = store.configValue
        compare(store.replaceFromBackup("{broken", 100).status, "invalid-format")
        compare(store.replaceFromBackup("{}", 100).status, "invalid-format")
        compare(store.replaceFromBackup("[]", 100).status, "empty")
        compare(store.replaceFromBackup(JSON.stringify([{ id: "x", title: "", text: "body" }]), 100).status, "invalid-record")
        compare(store.replaceFromBackup(JSON.stringify([{ title: "No ID", text: "body" }]), 100).status, "invalid-record")
        compare(store.replaceFromBackup(JSON.stringify([
            { id: "x", title: "One", text: "body" }, { id: "x", title: "Two", text: "body" }]), 100).status, "invalid-record")
        compare(store.replaceFromBackup(snapshot([
            { id: "x", title: "One", text: "body" }, { id: "y", title: "Two", text: "body" }]), 1).status, "limit")
        compare(store.configValue, before)
    }

    function test_storageGatesStillApply() {
        const before = store.configValue
        store.beforeCommit = function() { return false }
        compare(store.replaceFromBackup(snapshot([{ id: "x", title: "One", text: "body" }]), 100).status, "write-failed")
        store.beforeCommit = null
        store.enforceLocalConfigBudget = true
        compare(store.replaceFromBackup(snapshot([{ id: "x", title: "One", text: "x".repeat(1100000) }]), 100).status,
                "write-failed")
        compare(store.configValue, before)
    }

    function test_invalidConfiguration() {
        ignoreWarning("Invalid snippet configuration; changes are blocked")
        store.loadFromConfig("{broken")
        compare(store.replaceFromBackup(snapshot([{ id: "x", title: "One", text: "body" }]), 100).status, "invalid-config")
    }

    function test_historyKeys() {
        const key = HistoryKey.create()
        verify(/^local-[a-z0-9-]+$/.test(key), key)
        verify(key !== HistoryKey.create())
        compare(HistoryKey.forLibrary("", key), key)
        compare(HistoryKey.forLibrary("work", key), "shared-work")
        // A missing or edited local key never names another directory.
        compare(HistoryKey.forLibrary("", ""), "")
        compare(HistoryKey.forLibrary("", "../shared-work"), "")
        compare(HistoryKey.forLibrary("", "shared-work"), "")
    }
}
