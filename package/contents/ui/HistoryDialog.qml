/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "." as Local

// Lists the automatic snapshots of the library shown in settings and
// replaces its snippets with a chosen one after confirmation. The current
// snippets are saved to the history first, so a replacement can be undone.
Local.FittedDialog {
    id: dialog

    required property var store
    required property int maximumSnippets
    // The optional native BackupHistory, or null without the module.
    property var history: null
    property string libraryKey: ""
    property string libraryName: ""
    property bool enabledInSettings: false
    // False while the shown library cannot be changed, such as a shared
    // library that is read-only or being replaced.
    property bool writable: true
    // True while a restore replaces a missing or damaged shared library.
    property bool repairing: false
    signal notificationRequested(string message, int timeout)

    readonly property bool available: history !== null && libraryKey !== ""
    property var entries: []
    property int selectedIndex: -1
    readonly property var selected: selectedIndex >= 0 && selectedIndex < entries.length ? entries[selectedIndex] : null

    title: i18n("Backup History")
    modal: true
    standardButtons: Dialog.Close

    Local.BackupFormat { id: backupFormat }
    Local.AutoBackup { id: policySource }
    // The retention limits, the same as automatic snapshots use.
    property var policy: policySource.policy

    function reload() {
        entries = available ? history.list(libraryKey) : []
        selectedIndex = entries.length > 0 ? 0 : -1
    }

    function formatSize(bytes) {
        return bytes >= 1024 * 1024 ? i18n("%1 MiB", (bytes / 1024 / 1024).toFixed(1))
            : bytes >= 1024 ? i18n("%1 KiB", Math.round(bytes / 1024))
            : i18n("%1 bytes", bytes)
    }

    function describe(entry) {
        var date = Qt.formatDateTime(new Date(entry.createdAt), Qt.locale().dateTimeFormat(Locale.ShortFormat))
        return entry.valid
            ? i18np("%2 · %1 snippet · %3", "%2 · %1 snippets · %3", entry.snippets, date, formatSize(entry.bytes))
            : i18n("%1 · damaged, cannot be restored", date)
    }

    function statusMessage(status) {
        switch (status) {
        case "limit": return i18n("This snapshot has more snippets than the limit of %1. Raise it under General → Maximum number of snippets.",
                                    maximumSnippets)
        case "invalid-format":
        case "invalid-record":
        case "unsupported-version": return i18n("This snapshot is damaged and was not restored.")
        case "invalid-config": return i18n("The current snippet data is invalid. Reset it before restoring.")
        default: return i18n("Could not restore the snapshot. Your snippets were not changed.")
        }
    }

    // Validates the complete snapshot before changing anything.
    function restoreSelected() {
        if (!available || !(writable || repairing) || !selected || !selected.valid)
            return false
        var read = history.read(libraryKey, selected.id)
        var decoded = read.status === "ok" ? backupFormat.decode(read.text) : { status: "invalid-format" }
        if (decoded.status !== "ok" || !decoded.preserveIdentity) {
            notificationRequested(statusMessage(decoded.status === "ok" ? "invalid-format" : decoded.status), 5000)
            return false
        }
        // Reject a snapshot the store would refuse before writing anything.
        var prepared = store.prepareBackupReplacement(decoded.content, maximumSnippets)
        if (prepared.status !== "ok") {
            notificationRequested(statusMessage(prepared.status), 5000)
            return false
        }
        // Keep the current state recoverable before replacing it. Nothing is
        // pruned until the commit below succeeds, so a failed restore loses
        // no snapshot.
        if (store.configurationValid && store.count > 0) {
            var options = Object.assign({}, policy, { prune: false })
            var saved = history.save(libraryKey, backupFormat.encode(store.snippets), options)
            if (saved.status !== "ok" && saved.status !== "unchanged") {
                notificationRequested(statusMessage("write-failed"), 5000)
                return false
            }
        }
        var result = store.commitBackupReplacement(prepared)
        if (result.status !== "replaced") {
            notificationRequested(statusMessage(result.status), 5000)
            reload()
            return false
        }
        // Best effort: the restore already succeeded, and the next save prunes too.
        history.prune(libraryKey, policy)
        notificationRequested(i18np("Restored %1 snippet from the history", "Restored %1 snippets from the history", result.count), 3000)
        reload()
        return true
    }

    function clearHistory() {
        if (!available)
            return false
        var result = history.clear(libraryKey)
        reload()
        if (result.status !== "ok")
            notificationRequested(i18n("Could not delete every snapshot."), 5000)
        return result.status === "ok"
    }

    onAboutToShow: reload()

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.smallSpacing

        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            onLinkActivated: function(link) { Qt.openUrlExternally(link) }
            text: !dialog.history
                ? i18n("Backup history needs the <a href=\"%1\">optional native module</a>.", "https://github.com/Fooftilly/kopypast#optional-file-backups")
                : dialog.libraryName !== ""
                    ? i18n("Automatic snapshots of the shared library “%1”.", dialog.libraryName)
                    : i18n("Automatic snapshots of this widget's snippets.")
        }

        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            visible: dialog.history !== null
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            text: i18n("Up to 20 snapshots, 30 days and 5 MiB are kept per library; the newest is always kept. Snapshots are stored unencrypted in your home folder, readable only by you.")
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: Kirigami.Units.gridUnit * 10
            visible: dialog.history !== null

            ListView {
                id: list
                objectName: "historyList"
                clip: true
                model: dialog.entries
                currentIndex: dialog.selectedIndex
                delegate: ItemDelegate {
                    width: ListView.view.width
                    text: dialog.describe(modelData)
                    highlighted: index === dialog.selectedIndex
                    enabled: modelData.valid
                    onClicked: dialog.selectedIndex = index
                }

                Kirigami.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.largeSpacing * 4
                    visible: list.count === 0
                    text: i18n("No snapshots yet")
                    explanation: dialog.enabledInSettings
                        ? i18n("A snapshot is saved before the next change.")
                        : i18n("Turn on automatic backups in the General settings.")
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: dialog.history !== null

            Button {
                objectName: "clearHistoryButton"
                icon.name: "edit-delete"
                text: i18n("Delete History…")
                enabled: dialog.entries.length > 0
                onClicked: clearConfirmation.open()
            }

            Item { Layout.fillWidth: true }

            Button {
                objectName: "restoreSnapshotButton"
                icon.name: "document-revert"
                text: i18n("Restore…")
                enabled: (dialog.writable || dialog.repairing) && dialog.selected !== null && dialog.selected.valid
                    && dialog.store.configurationValid
                onClicked: restoreConfirmation.open()
            }
        }
    }

    Local.FittedDialog {
        id: restoreConfirmation
        objectName: "restoreConfirmation"
        parent: dialog.parent
        preferredWidth: Kirigami.Units.gridUnit * 24
        title: i18n("Replace snippets?")
        modal: true
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentItem: Label {
            wrapMode: Text.WordWrap
            text: !dialog.selected ? ""
                : i18np("Replace the current snippets with the %1 snippet from this snapshot? The current snippets are saved to the history first.",
                        "Replace the current snippets with the %1 snippets from this snapshot? The current snippets are saved to the history first.",
                        dialog.selected.snippets)
                    + (dialog.repairing
                        ? "\n\n" + i18n("This writes the shared library again. A damaged file is kept beside the new one.") : "")
        }
        onAccepted: dialog.restoreSelected()
    }

    Local.FittedDialog {
        id: clearConfirmation
        objectName: "clearConfirmation"
        parent: dialog.parent
        preferredWidth: Kirigami.Units.gridUnit * 24
        title: i18n("Delete backup history?")
        modal: true
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentItem: Label {
            wrapMode: Text.WordWrap
            text: i18n("Delete every automatic snapshot of these snippets? The snippets themselves are not changed.")
        }
        onAccepted: dialog.clearHistory()
    }
}
