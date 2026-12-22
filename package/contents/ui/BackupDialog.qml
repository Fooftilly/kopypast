/*
    SPDX-FileCopyrightText: 2025 Vladimir Kosolapov
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import org.kde.kirigami as Kirigami

Dialog {
    id: dialog
    required property var store
    required property int maximumSnippets
    signal notificationRequested(string message, int timeout)

    x: Math.round((parent.width - width) / 2)
    y: Math.round((parent.height - height) / 2)

    title: isBackup ? i18n("Backup Snippets") : i18n("Restore Snippets")
    modal: true
    // Apply does not close the dialog by itself, so a restore that fails
    // keeps the pasted text and shows the reason. See updateRestoreButton().
    standardButtons: isBackup ? Dialog.Close : Dialog.Apply | Dialog.Cancel

    // Load only the fixed, trusted optional module; a missing module must
    // not prevent ordinary clipboard backup/restore or widget installation.
    property var fileBackend: null
    readonly property bool fileAccessAvailable: fileBackend !== null
    property url pendingOverwriteUrl
    property string pendingOverwriteText

    Component.onCompleted: {
        try {
            fileBackend = Qt.createQmlObject(
                "import io.github.fooftilly.kopypast.fileio 1.0; BackupFile {}",
                dialog, "OptionalBackupFile")
        } catch (error) {
            fileBackend = null
        }
    }

    property bool isBackup: true
    property string backupContent: store.configurationValid
        ? backupFormat.encode(store.snippets)
        : store.configValue

    ClipboardWriter {
        id: clipboardWriter
    }

    BackupFormat {
        id: backupFormat
    }
    property bool isValid: !isBackup && textArea.text !== ""

    // Why the last restore, or opening its file, failed.
    property string restoreError: ""

    function showNotification(message, timeout = 3000) {
        notificationRequested(message, timeout)
    }

    function updateRestoreButton() {
        var button = standardButton(Dialog.Apply)
        if (button) {
            button.text = i18n("Restore")
            button.enabled = isValid
        }
    }

    onAboutToShow: {
        // Take a fresh snapshot for every opening. A restore edit or clear
        // must not break a binding needed by a later backup.
        textArea.text = isBackup ? backupContent : ""
        restoreError = ""
        updateRestoreButton()
    }

    onOpened: {
        updateRestoreButton()
        if (!isBackup)
            textArea.forceActiveFocus()
    }

    onClosed: {
        filePicker.close()
        overwriteDialog.close()
        pendingOverwriteText = ""
        pendingOverwriteUrl = ""
        textArea.clear()
    }
    onIsValidChanged: updateRestoreButton()

    onApplied: restore()

    // Closes the dialog only after snippets were restored.
    function restore() {
        if (isBackup || !isValid)
            return false

        var decoded = backupFormat.decode(textArea.text)
        var result = decoded.status !== "ok" ? { status: decoded.status }
            : store.restoreBackup(decoded.content, maximumSnippets, decoded.preserveIdentity)
        restoreError = restoreErrorText(result.status)
        if (restoreError !== "")
            return false

        if (result.status === "partial") {
            showNotification(i18np("Only restored %1 snippet due to maximum limit",
                                   "Only restored %1 snippets due to maximum limit",
                                   result.count))
        } else if (result.duplicates > 0) {
            showNotification(i18np("Restored %1 snippet, skipped %2 duplicate(s)",
                                   "Restored %1 snippets, skipped %2 duplicate(s)",
                                   result.count, result.duplicates))
        } else {
            showNotification(i18np("Successfully restored %1 snippet",
                                   "Successfully restored %1 snippets",
                                   result.count))
        }
        accept()
        return true
    }

    // Empty when snippets were restored.
    function restoreErrorText(status) {
        switch (status) {
        case "restored":
        case "partial":
            return ""
        case "unsupported-version":
            return i18n("Unsupported backup version")
        case "invalid-config":
            return i18n("Invalid snippet configuration")
        case "invalid-record":
            return i18n("Invalid snippet format")
        case "id-conflict":
            return i18n("Backup conflicts with an existing snippet. No snippets were restored.")
        case "write-failed":
            return i18n("Could not save restored snippets. No snippets were restored.")
        case "empty":
            return i18n("Backup contains no snippets")
        case "duplicates":
            return i18n("All snippets are duplicates")
        case "limit":
            return i18n("Cannot restore snippets: maximum limit (%1) reached", maximumSnippets)
        default:
            return i18n("Invalid backup format")
        }
    }

    function fileErrorText(status) {
        switch (status) {
        case "too-large":
            return i18n("Backup file exceeds the 16 MiB size limit")
        case "invalid-utf8":
        case "invalid-utf16":
            return i18n("Backup file contains invalid Unicode text")
        case "invalid-path":
            return i18n("Select a local regular file")
        default:
            return i18n("Could not read or write the backup file")
        }
    }

    function readBackupFile(url) {
        if (!fileAccessAvailable || !visible || isBackup)
            return
        const result = fileBackend.read(url)
        if (result.status === "ok")
            textArea.text = result.text
        else
            restoreError = fileErrorText(result.status)
    }

    function writeBackupFile(url, text, replaceExisting = false) {
        if (!fileAccessAvailable || !visible || !isBackup)
            return
        const result = fileBackend.write(url, text, replaceExisting)
        if (result.status === "ok") {
            showNotification(i18n("Backup file saved"))
        } else if (result.status === "exists" && !replaceExisting) {
            pendingOverwriteUrl = url
            pendingOverwriteText = text
            overwriteDialog.open()
        } else {
            showNotification(fileErrorText(result.status))
        }
    }

    FileDialog {
        id: filePicker
        title: dialog.isBackup ? i18n("Save backup file") : i18n("Open backup file")
        fileMode: dialog.isBackup ? FileDialog.SaveFile : FileDialog.OpenFile
        nameFilters: [i18n("JSON files (*.json)"), i18n("All files (*)")]
        defaultSuffix: dialog.isBackup ? "json" : ""
        // Always let our own explicit confirmation handle replacement.
        options: dialog.isBackup ? FileDialog.DontConfirmOverwrite : 0
        onAccepted: {
            if (dialog.isBackup)
                dialog.writeBackupFile(selectedFile, textArea.text)
            else
                dialog.readBackupFile(selectedFile)
        }
    }

    Dialog {
        id: overwriteDialog
        objectName: "backupOverwriteDialog"
        parent: dialog.contentItem
        anchors.centerIn: parent
        width: Math.min(parent.width, Kirigami.Units.gridUnit * 24)
        title: i18n("Replace existing backup?")
        modal: true
        standardButtons: Dialog.Yes | Dialog.Cancel
        contentItem: Label {
            text: i18n("The selected file already exists. Replace its contents?")
            wrapMode: Text.Wrap
        }
        onAccepted: dialog.writeBackupFile(dialog.pendingOverwriteUrl, dialog.pendingOverwriteText, true)
        onClosed: {
            dialog.pendingOverwriteUrl = ""
            dialog.pendingOverwriteText = ""
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Kirigami.Units.smallSpacing

        Label {
            Layout.fillWidth: true
            text: isBackup
                ? i18n("Copy and save the contents below to back up your snippets:")
                : i18n("Paste the backup contents below to restore your snippets:")
            wrapMode: Text.Wrap
            color: Kirigami.Theme.textColor
        }

        Button {
            objectName: "backupFileButton"
            visible: dialog.fileAccessAvailable
            text: dialog.isBackup ? i18n("Save to file") : i18n("Open file")
            icon.name: dialog.isBackup ? "document-save" : "document-open"
            onClicked: filePicker.open()
        }

        Label {
            objectName: "restoreError"
            Layout.fillWidth: true
            visible: dialog.restoreError !== ""
            text: dialog.restoreError
            wrapMode: Text.Wrap
            color: Kirigami.Theme.negativeTextColor
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: Kirigami.Units.smallSpacing

            TextArea {
                id: textArea
                width: parent.width
                readOnly: isBackup
                objectName: "backupText"
                text: ""
                // The reason applied to the previous text.
                onTextChanged: dialog.restoreError = ""
                placeholderText: !isBackup ? i18n("Backup Contents") : ""
                Accessible.name: i18n("Backup Contents")
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
            }
        }
    }

    ToolButton {
        visible: isBackup
        parent: textArea
        anchors {
            top: parent.top
            right: parent.right
            margins: Kirigami.Units.smallSpacing
        }
        property bool copied: false
        icon.name: copied ? "dialog-ok" : "edit-copy"
        icon.color: copied ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor
        display: ToolButton.IconOnly
        flat: true
        Accessible.name: i18n("Copy")
        ToolTip.text: Accessible.name
        ToolTip.visible: hovered
        ToolTip.delay: Kirigami.Units.toolTipDelay

        onClicked: {
            if (!clipboardWriter.copyText(textArea.text))
                return
            copied = true
            resetTimer.restart()
        }

        Timer {
            id: resetTimer
            interval: 2000
            onTriggered: parent.copied = false
        }

        Behavior on icon.color {
            ColorAnimation { duration: Kirigami.Units.shortDuration }
        }
    }

    ToolButton {
        visible: !isBackup && textArea.text.length === 0
        parent: textArea
        anchors {
            top: parent.top
            right: parent.right
            margins: Kirigami.Units.smallSpacing
        }
        icon.name: "edit-paste"
        icon.color: Kirigami.Theme.textColor
        display: ToolButton.IconOnly
        flat: true
        Accessible.name: i18n("Paste")
        ToolTip.text: Accessible.name
        ToolTip.visible: hovered
        ToolTip.delay: Kirigami.Units.toolTipDelay

        onClicked: {
            textArea.paste()
        }
    }
}