/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtQuick.Controls
import QtTest
import io.github.fooftilly.kopypast.fileio 1.0
import "../../package/contents/ui" as Local

// Automatic snapshots through the installed native module, then restore and
// delete them from the settings dialog. Run with a private XDG_DATA_HOME.
Item {
    id: fixture
    width: 640
    height: 520

    function substitute(text, args) {
        for (let i = 0; i < args.length; i++)
            text = text.replace("%" + (i + 1), String(args[i]))
        return text
    }
    function i18n(text, ...args) { return substitute(text, args) }
    function i18np(single, plural, count, ...args) {
        return substitute(count === 1 ? single : plural, [count].concat(args))
    }

    Local.SnippetModel { id: store }
    BackupHistory { id: history }
    Local.AutoBackup {
        id: autoBackup
        history: history
        store: store
        libraryKey: "local-integration"
        enabled: true
    }
    Local.HistoryDialog {
        id: dialog
        parent: fixture
        store: store
        maximumSnippets: 10
        history: history
        libraryKey: "local-integration"
        enabledInSettings: true
        preferredWidth: 520
        preferredHeight: 420
    }
    SignalSpy { id: notices; target: dialog; signalName: "notificationRequested" }

    TestCase {
        name: "InstalledHistoryDialog"
        when: windowShown

        function control(parent, name) {
            const item = findChild(parent, name)
            verify(item !== null, name)
            return item
        }

        // Clicks only reach a control that is laid out inside the dialog.
        function clickInside(item) {
            const box = function(target) {
                const p = target.mapToItem(fixture, 0, 0)
                return { x: Math.round(p.x), y: Math.round(p.y), w: Math.round(target.width), h: Math.round(target.height) }
            }
            tryVerify(function() {
                const b = box(item), d = box(dialog.contentItem)
                return b.w > 0 && b.h > 0 && b.x >= d.x && b.y >= d.y
                    && b.x + b.w <= d.x + d.w && b.y + b.h <= d.y + d.h
            }, 3000, item.objectName + " " + JSON.stringify(box(item))
                + " outside content " + JSON.stringify(box(dialog.contentItem))
                + " dialog " + JSON.stringify(box(dialog.background || dialog.contentItem)))
            mouseClick(item)
        }

        function titles() {
            return store.snippets.map(function(record) { return record.title })
        }

        function test_snapshotRestoreAndClear() {
            compare(history.clear("local-integration").status, "ok")
            store.loadFromConfig(JSON.stringify([{ id: "a", title: "Original", text: "body" }]))
            autoBackup.reset()
            // An accidental edit: the state before it is saved.
            verify(store.set(0, { title: "Mistake", text: "body" }))
            compare(autoBackup.lastStatus, "ok")
            compare(history.list("local-integration").length, 1)

            dialog.open()
            tryCompare(dialog, "opened", true)
            compare(dialog.entries.length, 1)
            compare(dialog.selected.snippets, 1)
            const restore = control(dialog.contentItem, "restoreSnapshotButton")
            verify(restore.enabled)
            clickInside(restore)
            const confirmation = control(fixture, "restoreConfirmation")
            tryCompare(confirmation, "opened", true)
            confirmation.accept()
            tryCompare(notices, "count", 1)
            compare(titles(), ["Original"])
            compare(store.get(0).id, "a")
            // The replaced state went to the history first.
            compare(dialog.entries.length, 2)
            const newest = history.read("local-integration", dialog.entries[0].id)
            compare(newest.status, "ok")
            verify(newest.text.indexOf("Mistake") >= 0)

            clickInside(control(dialog.contentItem, "clearHistoryButton"))
            const clear = control(fixture, "clearConfirmation")
            tryCompare(clear, "opened", true)
            clear.accept()
            tryCompare(dialog, "entries", [])
            compare(history.list("local-integration").length, 0)
            compare(titles(), ["Original"])
            dialog.close()
        }

        function test_readOnlyLibraryCannotBeRestored() {
            compare(history.clear("local-integration").status, "ok")
            store.loadFromConfig(JSON.stringify([{ id: "a", title: "Original", text: "body" }]))
            autoBackup.reset()
            verify(store.set(0, { title: "Changed", text: "body" }))
            compare(history.list("local-integration").length, 1)
            dialog.writable = false
            dialog.open()
            tryCompare(dialog, "opened", true)
            verify(!control(dialog.contentItem, "restoreSnapshotButton").enabled)
            // Nothing is saved or replaced, even when called directly.
            verify(!dialog.restoreSelected())
            compare(history.list("local-integration").length, 1)
            compare(titles(), ["Changed"])
            dialog.close()
            tryCompare(dialog, "visible", false)
            dialog.writable = true
        }

        function test_withoutNativeModule() {
            compare(history.clear("local-integration").status, "ok")
            store.loadFromConfig(JSON.stringify([{ id: "a", title: "Kept", text: "body" }]))
            dialog.history = null
            dialog.open()
            tryCompare(dialog, "opened", true)
            compare(dialog.entries, [])
            verify(!control(dialog.contentItem, "restoreSnapshotButton").enabled)
            dialog.close()
            dialog.history = history
            compare(titles(), ["Kept"])
        }
    }
}
