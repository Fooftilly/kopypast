/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtQuick.Controls
import QtTest
import "../package/contents/ui" as Local

Item {
    id: snippetsPage
    width: 640
    height: 480

    // Standalone dialog context, equivalent to its settings-page inputs.
    function i18n(text, first, second) {
        return first === undefined ? text : text.replace("%1", String(first)).replace("%2", String(second))
    }
    function i18np(single, plural, count, duplicates) {
        return (count === 1 ? single : plural).replace("%1", String(count)).replace("%2", String(duplicates))
    }

    Local.SnippetModel { id: snippetModel }
    Local.BackupFormat { id: codec }
    SignalSpy { id: notices; target: backupDialog; signalName: "notificationRequested" }

    Local.BackupDialog {
        id: backupDialog
        parent: snippetsPage
        store: snippetModel
        maximumSnippets: 3
        width: 500
        height: 360
    }

    TestCase {
        name: "BackupDialogLifecycle"
        when: windowShown

        function init() {
            notices.clear()
        }

        function cleanup() {
            if (backupDialog.visible)
                backupDialog.reject()
            tryCompare(backupDialog, "visible", false)
        }

        function restoreButton() {
            return backupDialog.standardButton(Dialog.Apply)
        }

        function pressRestore() {
            // Not at a position: the footer may still be moving its buttons.
            verify(restoreButton().visible && restoreButton().enabled)
            restoreButton().click()
        }

        function errorLabel() {
            return findChild(backupDialog.contentItem, "restoreError")
        }

        // Presses Restore; the dialog must close and say what it did.
        function acceptRestore(raw, timeout = 3000) {
            backupDialog.isBackup = false
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            const input = findChild(backupDialog.contentItem, "backupText")
            verify(input !== null)
            input.text = raw
            compare(restoreButton().text, "Restore")
            verify(restoreButton().enabled)
            pressRestore()
            tryCompare(backupDialog, "visible", false)
            tryCompare(notices, "count", 1)
            compare(notices.signalArguments[0][1], timeout)
            return notices.signalArguments[0][0]
        }

        function test_legacyRestore() {
            snippetModel.loadFromConfig("[]")
            compare(acceptRestore('[{"title":"Legacy","text":"body"}]'),
                "Successfully restored 1 snippet")
            compare(snippetModel.count, 1)
            compare(snippetModel.get(0).title, "Legacy")
        }

        function test_versionedRestorePreservesIdentities() {
            snippetModel.loadFromConfig("[]")
            const raw = codec.encode([
                {id:"a", title:"Same", text:"body", category:"Work"},
                {id:"b", title:"Same", text:"body", category:"Personal"}
            ])
            compare(acceptRestore(raw), "Successfully restored 2 snippets")
            compare(snippetModel.count, 2)
            compare(snippetModel.get(0).id, "a")
            compare(snippetModel.get(1).id, "b")
            compare(snippetModel.get(1).category, "Personal")
        }

        // Stand-in for the native file access.
        QtObject {
            id: files
            property string content: ""
            function read(url) { return {status:"ok", text:content} }
            function write(url, text, replace) { content = text; return {status:"ok"} }
        }

        function test_specialSpacesSurvive_data() {
            return [
                {tag:"pasted", file:false, raw:false},
                {tag:"file", file:true, raw:false},
                {tag:"older file", file:true, raw:true}
            ]
        }

        // Through the dialog's text field, in both directions.
        function test_specialSpacesSurvive(data) {
            const title = "10\u00a0km"
            const body = "one\u2028two\u2029three\u00a0four\r\n"
            const original = backupDialog.fileBackend
            backupDialog.fileBackend = files
            snippetModel.loadFromConfig(JSON.stringify([{id:"a", title:title, text:body}]))
            backupDialog.isBackup = true
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            const input = findChild(backupDialog.contentItem, "backupText")
            const shown = input.text
            backupDialog.writeBackupFile("file:///backup.json", backupDialog.savedContent)
            if (data.raw)
                files.content = JSON.stringify(JSON.parse(files.content))
            backupDialog.reject()
            tryCompare(backupDialog, "visible", false)

            snippetModel.loadFromConfig("[]")
            backupDialog.isBackup = false
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            if (data.file)
                backupDialog.readBackupFile("file:///backup.json")
            else
                input.text = shown
            verify(backupDialog.restore())
            tryCompare(backupDialog, "visible", false)
            compare(snippetModel.get(0).title, title)
            compare(snippetModel.get(0).text, body)
            backupDialog.fileBackend = original
        }

        function test_repairOfAFullLibrary() {
            snippetModel.loadFromConfig(JSON.stringify(["a", "b", "c"].map(function(id) {
                return {id:id, title:id, text:"body"}
            })))
            backupDialog.repairing = true
            const message = acceptRestore(codec.encode([{id:"d", title:"d", text:"body"}]), 6000)
            backupDialog.repairing = false
            compare(message, "The shared library works again, with 3 snippets. "
                + "Only restored 0 snippets due to maximum limit. "
                + "You can raise the limit under General → Maximum number of snippets.")
            compare(snippetModel.count, 3)
        }

        function test_rejectedRestore_data() {
            return [
                {tag:"malformed", raw:"[", message:"Invalid backup format"},
                {tag:"future-version", raw:'{"format":"io.github.fooftilly.kopypast","version":99,"snippets":[]}', message:"Unsupported backup version"},
                {tag:"invalid-record", raw:"[null]", message:"Invalid snippet format"},
                {tag:"conflicting-id", raw:'{"format":"io.github.fooftilly.kopypast","version":1,"snippets":[{"id":"new","title":"New","text":"new"},{"id":"a","title":"Changed","text":"body"}]}', message:"These snippets changed since the backup: “Original”. Nothing was restored yet, and they will not be overwritten."},
                {tag:"duplicates", raw:'[{"title":"Original","text":"body"}]', message:"All snippets are duplicates"},
                {tag:"empty", raw:"[]", message:"Backup contains no snippets"}
            ]
        }

        function test_rejectedRestore(data) {
            snippetModel.loadFromConfig('[{"id":"a","title":"Original","text":"body"}]')
            const before = snippetModel.configValue
            backupDialog.isBackup = false
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            const input = findChild(backupDialog.contentItem, "backupText")
            verify(!errorLabel().visible)
            input.text = data.raw
            pressRestore()
            // Still open, with the text and the reason.
            wait(50)
            verify(backupDialog.opened)
            compare(input.text, data.raw)
            verify(errorLabel().visible)
            compare(errorLabel().text, data.message)
            compare(notices.count, 0)
            compare(snippetModel.configValue, before)
            compare(snippetModel.count, 1)

            // The corrected text can be restored right away.
            input.text = '[{"title":"Corrected","text":"body"}]'
            verify(!errorLabel().visible)
            pressRestore()
            tryCompare(backupDialog, "visible", false)
            compare(snippetModel.count, 2)
        }

        function test_conflictChoice_data() {
            return [
                {tag:"skip", button:"skipConflictsButton", titles:["<b>Edited</b>", "Deleted"],
                 message:"Restored 1 snippet, skipped 1 that changed since the backup"},
                {tag:"copy", button:"copyConflictsButton", titles:["<b>Edited</b>", "Original (copy)", "Deleted"],
                 message:"Successfully restored 2 snippets"}
            ]
        }

        function test_conflictChoice(data) {
            snippetModel.loadFromConfig('[{"id":"a","title":"<b>Edited</b>","text":"mine"}]')
            const choice = findChild(backupDialog.contentItem, data.button)
            backupDialog.isBackup = false
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            verify(!choice.visible)
            findChild(backupDialog.contentItem, "backupText").text = codec.encode([
                {id:"a", title:"Original", text:"old"}, {id:"c", title:"Deleted", text:"gone"}])
            pressRestore()
            tryCompare(choice, "visible", true)
            verify(errorLabel().text.indexOf("“<b>Edited</b>”") >= 0)
            choice.click()
            tryCompare(backupDialog, "visible", false)
            compare(snippetModel.snippets.map(function(s) { return s.title }), data.titles)
            compare(snippetModel.get(0).text, "mine")
            compare(notices.signalArguments[0][0], data.message)
        }

        function test_longConflictListIsShortened() {
            const titles = []
            for (let i = 1; i <= 7; ++i)
                titles.push("T" + i)
            compare(backupDialog.listTitles(titles), "“T1”, “T2”, “T3”, “T4”, “T5” and 2 more")
        }

        function test_capacity() {
            snippetModel.loadFromConfig('[{"id":"a","title":"Original","text":"body"}]')
            compare(acceptRestore('[{"title":"One","text":"one"},{"title":"Two","text":"two"},{"title":"Three","text":"three"}]', 6000),
                "Only restored 2 snippets due to maximum limit. You can raise the limit under General → Maximum number of snippets.")
            compare(snippetModel.count, 3)

            // Full: nothing fits, so the dialog stays open.
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            findChild(backupDialog.contentItem, "backupText").text = '[{"title":"Four","text":"four"}]'
            pressRestore()
            verify(backupDialog.opened)
            compare(errorLabel().text, "Cannot restore snippets: maximum limit (3) reached. You can raise the limit under General → Maximum number of snippets.")
        }

        function test_switchModes() {
            snippetModel.loadFromConfig('[{"title":"Original","text":"body"}]')
            const input = findChild(backupDialog.contentItem, "backupText")
            verify(input !== null)

            backupDialog.isBackup = true
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            compare(JSON.parse(input.text).snippets[0].title, "Original")
            verify(backupDialog.standardButton(Dialog.Apply) === null)
            backupDialog.close()
            tryCompare(backupDialog, "visible", false)

            backupDialog.isBackup = false
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            compare(input.text, "")
            verify(!restoreButton().enabled)
            input.text = '[{"title":"Unsaved","text":"draft"}]'
            verify(restoreButton().enabled)
            backupDialog.reject()
            tryCompare(backupDialog, "visible", false)
            compare(snippetModel.count, 1)

            snippetModel.append({title:"New", text:"new body"})
            backupDialog.isBackup = true
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            compare(JSON.parse(input.text).snippets.length, 2)
            compare(JSON.parse(input.text).snippets[1].title, "New")
            backupDialog.close()
            tryCompare(backupDialog, "visible", false)

            snippetModel.loadFromConfig("[null]")
            backupDialog.open()
            tryCompare(backupDialog, "opened", true)
            compare(input.text, "[null]")
            backupDialog.close()
            tryCompare(backupDialog, "visible", false)
        }
    }
}
