/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick

// Opt-in automatic history of one snippet library. When a burst of changes
// starts, the state from before the change is saved as a versioned backup
// snapshot, at most once per interval. Copying a snippet only updates usage
// statistics and starts no snapshot. Only validated records are saved: an
// invalid configuration is never recorded and never replaces a snapshot,
// and existing snapshots are never rewritten.
QtObject {
    id: autoBackup

    // The optional native BackupHistory, or null without the module.
    property var history: null
    // The active SnippetModel.
    property var store: null
    // Directory name of the library's history, such as "local-…" or
    // "shared-<library>". Each library keeps its own history.
    property string libraryKey: ""
    property bool enabled: false
    property int interval: 10 * 60 * 1000
    readonly property var policy: ({ maxCount: 20, maxAgeDays: 30, maxBytes: 5 * 1024 * 1024 })
    readonly property bool available: history !== null && libraryKey !== ""
    // Status of the last save attempt: "", "ok", "unchanged", "throttled"
    // or an error.
    property string lastStatus: ""
    // Overridable clock for tests.
    property var now: function() { return Date.now() }

    readonly property BackupFormat format: BackupFormat {}

    // The last valid records seen for libraryKey, and when a snapshot of
    // this library was last saved.
    property var previous: null
    property string previousKey: ""
    property string trackedLibrary: ""
    property var trackedStore: null
    property double lastSavedAt: 0

    // Everything a user edits, in order; not usage counts or dates.
    function contentKey(records) {
        return JSON.stringify(records.map(function(record) {
            return [record.id, record.title, record.text, record.category, record.tags, record.favorite]
        }))
    }

    function reset() {
        trackedLibrary = libraryKey
        trackedStore = store
        lastSavedAt = 0
        previous = null
        previousKey = ""
        track()
    }

    // An automatic save is also throttled by the history itself, from its
    // newest snapshot, so another widget or a reopened settings page cannot
    // save this library more often than once per interval.
    function save(records, automatic) {
        if (!enabled || !available || !records || records.length === 0)
            return false
        var options = Object.assign({}, policy)
        if (automatic)
            options.minInterval = interval
        var result = history.save(libraryKey, format.encode(records), options)
        lastStatus = result.status
        if (result.status === "ok" || result.status === "unchanged" || result.status === "throttled") {
            lastSavedAt = now()
            return true
        }
        console.warn("Kopypast: automatic backup failed: " + result.status)
        return false
    }

    function track() {
        if (!store || !store.configurationValid)
            return
        if (trackedLibrary !== libraryKey || trackedStore !== store) {
            reset()
            return
        }
        var records = store.snippets
        var key = contentKey(records)
        var elapsed = now() - lastSavedAt
        // Negative after the clock was set back, which must not stop backups
        // until it catches up.
        if (previous !== null && key !== previousKey && (elapsed >= interval || elapsed < 0))
            save(previous, true)
        previous = records
        previousKey = key
    }

    // Save the current state now, for example before replacing it.
    function saveCurrent() {
        if (!store || !store.configurationValid)
            return false
        return save(store.snippets)
    }

    onStoreChanged: reset()
    onLibraryKeyChanged: reset()

    property Connections storeConnection: Connections {
        target: autoBackup.store
        function onSnippetsChanged() { autoBackup.track() }
        function onConfigurationValidChanged() { autoBackup.track() }
    }
}
