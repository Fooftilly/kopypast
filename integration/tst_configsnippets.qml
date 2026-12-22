/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
// qmllint disable missing-property
// This test reaches into objects qmllint cannot type: the settings page comes from a Loader, whose item is typed QObject.
import QtQuick
import QtQuick.Controls
import QtTest
import "../package/contents/ui" as Local

// The Snippets settings page lists the shared library it selects and writes
// each change to that library at once, leaving the widget's own snippets
// (saved on Apply) unchanged.
Item {
    id: fixture
    width: 800
    height: 600

    function i18n(text, arg) {
        return arg === undefined ? text : text.replace("%1", String(arg))
    }
    function i18np(singular, plural, count, arg) {
        return (count === 1 ? singular : plural).replace("%1", String(count)).replace("%2", String(arg))
    }
    // The last notification action, such as Undo.
    property var lastAction: null
    function applicationWindow() {
        return {
            showPassiveNotification: function(message, timeout, actionText, action) {
                fixture.lastAction = typeof action === "function" ? action : null
            }
        }
    }
    readonly property QtObject plasmoid: QtObject {
        readonly property QtObject configuration: QtObject {
            property string sharedLibrary: ""
            property string snippets: "[]"
            property int maxSnippets: 100
            property string defaultTemplate: ""
            property bool handleVariables: true
            property bool autoBackup: false
            property string backupHistoryKey: "local-settings"
        }
    }

    // In-memory stand-in for the optional native backend: one library file
    // with a compare-and-swap revision.
    QtObject {
        id: fake
        property var files: ({})
        property int revisions: 0
        property string watchedLibrary: ""
        signal snapshotChanged(string name)
        function encode(records) {
            return JSON.stringify({format:"io.github.fooftilly.kopypast", version:1, snippets:records})
        }
        function readSnapshot(name) {
            return files[name] === undefined ? {status:"missing"}
                : {status:"ok", text:files[name].text, revision:files[name].revision}
        }
        function commit(name, revision, text) {
            if (text.length > 10000)
                return {status:"too-large"}
            if (files[name] === undefined)
                return {status:"missing"}
            if (files[name].revision !== revision)
                return {status:"conflict"}
            const next = "r" + (++revisions)
            files[name] = {text:text, revision:next}
            return {status:"ok", revision:next}
        }
        function replaceDamaged(name, revision, text) {
            return commit(name, revision, text)
        }
        function create(name, content) {
            if (files[name] !== undefined)
                return {status:"exists"}
            files[name] = {text:content, revision:"r0"}
            return {status:"ok", revision:"r0"}
        }
        function watchLibrary(name) { watchedLibrary = name; return true }
        function stopWatching() { watchedLibrary = "" }
    }

    // In-memory stand-in for the native BackupHistory.
    QtObject {
        id: fakeHistory
        property var saved: []
        function save(key, content, policy) {
            const last = saved.length > 0 ? saved[saved.length - 1] : null
            if (last && last.key === key && last.content === content)
                return {status:"unchanged"}
            saved = saved.concat([{key:key, content:content}])
            return {status:"ok", id:"0000000000001-x"}
        }
        function list(key) { return [] }
    }

    Local.BackupFormat { id: codec }

    Loader {
        id: loader
        anchors.fill: parent
        active: false
    }

    TestCase {
        name: "ConfigSnippetsSharedLibrary"
        when: windowShown

        readonly property string localSnippets: '[{"id":"local","title":"Local","text":"own"}]'

        function init() {
            fake.files = {}
            fake.revisions = 0
            fake.create("team", fake.encode([{id:"s1", title:"Shared", text:"one"}]))
            fake.create("other", fake.encode([{id:"o1", title:"Other", text:"two"}]))
            fixture.lastAction = null
            fixture.plasmoid.configuration.snippets = localSnippets
            // As Plasma creates the page, with the saved values. The loader is
            // still inactive, so the page is created once, by activating it.
            loader.setSource("../package/contents/ui/configSnippets.qml", {cfg_snippets: localSnippets})
            loader.active = true
            tryVerify(function() { return loader.status === Loader.Ready })
            const page = loader.item
            page.listBackend = fake
        }

        function cleanup() {
            loader.active = false
        }

        function sharedTitles(name) {
            return JSON.parse(fake.files[name || "team"].text).snippets.map(function(record) { return record.title })
        }

        function test_localSnippetsByDefault() {
            const page = loader.item
            compare(page.snippetModel.count, 1)
            compare(page.snippetModel.get(0).title, "Local")
            verify(page.storeWritable)
            verify(!findChild(page, "settingsLibraryStatus").visible)
        }

        function test_limitIsExplained() {
            const page = loader.item
            const notice = findChild(page, "snippetLimitNotice")
            verify(!notice.visible)
            fixture.plasmoid.configuration.maxSnippets = 1
            tryCompare(notice, "visible", true)
            verify(notice.text.indexOf("The limit of 1 snippet is reached.") === 0, notice.text)
            fixture.plasmoid.configuration.maxSnippets = 100
            tryCompare(notice, "visible", false)
        }

        // The popup writes to the configuration while the page is open.
        // Plasma then writes every cfg_ value back on OK and Apply.
        function test_popupChangesSurviveSaving() {
            const page = loader.item
            const configuration = fixture.plasmoid.configuration
            const warning = findChild(page, "localSnippetsConflict")
            const changed = '[{"id":"local","title":"Local","text":"own","usageCount":3},{"id":"new","title":"Added in popup","text":"new"}]'
            configuration.snippets = changed
            compare(page.snippetModel.count, 2)
            configuration.snippets = page.cfg_snippets
            compare(configuration.snippets, changed)

            // With a change of the page's own, both are saved.
            verify(page.snippetModel.append({title:"Added in settings", text:"x"}))
            const saved = JSON.parse(configuration.snippets)
            saved[0].usageCount = 4
            configuration.snippets = JSON.stringify(saved)
            configuration.snippets = page.cfg_snippets
            const records = JSON.parse(configuration.snippets)
            compare(records.map(function(record) { return record.title }), ["Local", "Added in popup", "Added in settings"])
            compare(records[0].usageCount, 4)
            verify(!warning.visible)
        }

        function test_conflictWithThePopupIsAnnounced() {
            const page = loader.item
            const configuration = fixture.plasmoid.configuration
            const warning = findChild(page, "localSnippetsConflict")
            verify(page.snippetModel.set(0, {title:"Settings title", text:"own"}))
            configuration.snippets = '[{"id":"local","title":"Popup title","text":"own"}]'
            compare(page.snippetModel.get(0).title, "Settings title")
            tryCompare(warning, "visible", true)
            configuration.snippets = page.cfg_snippets
            compare(JSON.parse(configuration.snippets)[0].title, "Settings title")
            tryCompare(warning, "visible", false)
        }

        function test_sharedLibraryIsEditedImmediately() {
            const page = loader.item
            page.cfg_sharedLibrary = "team"
            compare(page.snippetModel.count, 1)
            compare(page.snippetModel.get(0).title, "Shared")
            verify(page.storeWritable)
            tryCompare(findChild(page, "settingsLibraryStatus"), "visible", true)
            verify(findChild(page, "addSnippetButton").enabled)

            verify(page.snippetModel.append({title:"Added in settings", text:"two"}))
            compare(sharedTitles(), ["Shared", "Added in settings"])
            verify(page.snippetModel.set(0, {title:"Renamed", text:"one"}))
            compare(sharedTitles(), ["Renamed", "Added in settings"])
            // The widget's own snippets are not touched.
            compare(page.cfg_snippets, localSnippets)

            page.cfg_sharedLibrary = ""
            compare(page.snippetModel.count, 1)
            compare(page.snippetModel.get(0).title, "Local")
        }

        function test_sharedEditBeforeApplyIsBackedUp() {
            const page = loader.item
            fakeHistory.saved = []
            fixture.plasmoid.configuration.autoBackup = true
            page.backupHistory = fakeHistory
            page.cfg_sharedLibrary = "team"
            compare(page.snippetModel.get(0).title, "Shared")
            verify(page.snippetModel.set(0, {title:"Edited before Apply", text:"one"}))
            compare(sharedTitles(), ["Edited before Apply"])
            // The state before the edit went to the shared library's history.
            compare(fakeHistory.saved.length, 1)
            compare(fakeHistory.saved[0].key, "shared-team")
            compare(codec.decode(fakeHistory.saved[0].content).content.indexOf("Edited"), -1)
            verify(codec.decode(fakeHistory.saved[0].content).content.indexOf("Shared") >= 0)

            // Local edits wait for Apply and are not recorded from here.
            page.cfg_sharedLibrary = ""
            verify(page.snippetModel.set(0, {title:"Local edit", text:"own"}))
            compare(fakeHistory.saved.length, 1)
            fixture.plasmoid.configuration.autoBackup = false
        }

        function test_conflictBlocksUntilRefresh() {
            const page = loader.item
            page.cfg_sharedLibrary = "team"
            // Another widget saves first; this page must not overwrite it.
            compare(fake.commit("team", fake.files["team"].revision,
                fake.encode([{id:"s1", title:"From other widget", text:"one"}])).status, "ok")
            verify(!page.snippetModel.append({title:"Stale", text:"x"}))
            compare(sharedTitles(), ["From other widget"])
            verify(!page.storeWritable)
            verify(!findChild(page, "addSnippetButton").enabled)
            const status = findChild(page, "settingsLibraryStatus")
            tryCompare(status, "visible", true)
            // Refresh rereads the library; it never writes.
            status.actions[0].trigger()
            verify(page.storeWritable)
            compare(page.snippetModel.get(0).title, "From other widget")
            verify(page.snippetModel.append({title:"After refresh", text:"y"}))
            compare(sharedTitles(), ["From other widget", "After refresh"])
            compare(page.cfg_snippets, localSnippets)
        }

        function test_tooLargeChangeIsExplained() {
            const page = loader.item
            const label = findChild(page, "rejectedChange")
            page.cfg_sharedLibrary = "team"
            verify(!label.visible)
            verify(!page.snippetModel.append({title:"Large", text:"x".repeat(10000)}))
            tryCompare(label, "visible", true)
            compare(label.text, "Change not saved: the shared library would exceed 16 MiB.")
            verify(page.storeWritable)
            verify(page.snippetModel.append({title:"Small", text:"y"}))
            tryCompare(label, "visible", false)
            compare(sharedTitles("team"), ["Shared", "Small"])
        }

        function test_undoStaysInItsLibrary() {
            const page = loader.item
            page.cfg_sharedLibrary = "team"
            page.deleteSnippet(0)
            compare(sharedTitles("team"), [])
            verify(fixture.lastAction !== null)
            // Both libraries use the same shared model object.
            page.cfg_sharedLibrary = ""
            page.cfg_sharedLibrary = "other"
            fixture.lastAction()
            compare(sharedTitles("other"), ["Other"])
            compare(sharedTitles("team"), [])

            // Undo still works in the library it came from.
            page.deleteSnippet(0)
            compare(sharedTitles("other"), [])
            fixture.lastAction()
            compare(sharedTitles("other"), ["Other"])
        }

        function test_noticesMatchPersistence() {
            const page = loader.item
            const metadata = findChild(page, "metadataPersistenceNote")
            verify(metadata.text.indexOf("Apply the widget settings to save") >= 0)
            verify(!findChild(page, "sharedModeNotice").visible)
            page.cfg_sharedLibrary = "team"
            verify(metadata.text.indexOf("saved to the shared library immediately") >= 0)
            const notice = findChild(page, "sharedModeNotice")
            tryCompare(notice, "visible", true)
            verify(notice.text.indexOf("from the popup") < 0)
            // Applied: nothing is left to announce.
            fixture.plasmoid.configuration.sharedLibrary = "team"
            tryCompare(notice, "visible", false)
            page.cfg_sharedLibrary = ""
            tryCompare(notice, "visible", true)
            verify(notice.text.indexOf("its own snippets again") >= 0)
            fixture.plasmoid.configuration.sharedLibrary = ""
            tryCompare(notice, "visible", false)
            verify(metadata.text.indexOf("Apply the widget settings to save") >= 0)
        }

        function test_sharedLibraryBackupRoundTrip() {
            // Back up one shared library from the settings page and restore
            // it into another; identities survive and nothing is local.
            const page = loader.item
            page.cfg_sharedLibrary = "team"
            verify(page.snippetModel.append({title:"Second", text:"two", category:"Work", tags:["git"]}))
            const backup = codec.encode(page.snippetModel.snippets)
            const ids = page.snippetModel.snippets.map(function(record) { return record.id })

            page.cfg_sharedLibrary = "other"
            const decoded = codec.decode(backup)
            compare(decoded.status, "ok")
            const result = page.snippetModel.restoreBackup(decoded.content, 100, decoded.preserveIdentity)
            compare(result.status, "restored")
            compare(result.count, 2)
            compare(sharedTitles("other"), ["Other", "Shared", "Second"])
            const restored = JSON.parse(fake.files["other"].text).snippets
            compare(restored.slice(1).map(function(record) { return record.id }), ids)
            compare(restored[2].category, "Work")
            compare(restored[2].tags, ["git"])

            // Restoring the same backup again changes nothing.
            compare(page.snippetModel.restoreBackup(decoded.content, 100, true).status, "duplicates")
            compare(sharedTitles("other"), ["Other", "Shared", "Second"])
            compare(page.cfg_snippets, localSnippets)
        }

        // A damaged library can be copied, and restored from the page.
        function test_damagedLibraryCanBeRestored() {
            const page = loader.item
            fake.files["team"] = {text:"{\"broken\": true}", revision:"damaged"}
            page.cfg_sharedLibrary = "team"
            verify(!page.storeWritable)
            const restoreButton = findChild(page, "restoreButton")
            verify(restoreButton.enabled)
            const status = findChild(page, "settingsLibraryStatus")
            verify(status.text.indexOf("damaged") >= 0)
            verify(status.text.indexOf("Use Restore or History") >= 0)
            const copy = status.actions.find(function(action) { return action.objectName === "copyDamagedData" })
            verify(copy.visible)

            restoreButton.click()
            const text = findChild(page, "backupText")
            tryVerify(function() { return text !== null && text.visible })
            verify(findChild(page, "repairNote").visible)
            text.text = codec.encode([{id:"r", title:"Restored", text:"body"}])
            findChild(page, "restoreDialog").restore()
            compare(sharedTitles("team"), ["Restored"])
            verify(page.storeWritable)
            verify(!copy.visible)
            compare(page.cfg_snippets, localSnippets)
        }

        // Every visible line of a row stays inside that row.
        function test_rowsFitTheirText() {
            const page = loader.item
            page.cfg_snippets = JSON.stringify([
                {id:"a", title:"Grouped", text:"body", category:"Work", tags:["git", "review"]},
                {id:"b", title:"Plain", text:"body"},
                {id:"c", title:"Tagged", text:"body", tags:["only"]}
            ])
            const list = findChild(page, "settingsSnippetList")
            tryCompare(list, "count", 3)
            // Rows are created once the page has been laid out.
            tryVerify(function() { return list.itemAtIndex(2) !== null })
            for (let index = 0; index < 3; ++index) {
                const row = list.itemAtIndex(index)
                verify(row !== null)
                waitForItemPolished(row)
                const labels = []
                collectLabels(row, labels)
                verify(labels.length >= 2)
                for (const label of labels) {
                    const p = label.mapToItem(row, 0, 0)
                    verify(p.y >= -0.5 && p.y + label.height <= row.height + 0.5,
                           "row " + index + " line '" + label.text + "' spans " + p.y + "–"
                           + (p.y + label.height) + " in a row of height " + row.height)
                }
            }
            page.cfg_snippets = localSnippets
        }

        // Dragging a row by its handle moves it once, on drop, and the
        // dragged row keeps its own size and returns to the list.
        function test_dragReordersRows() {
            // Moving the model inside the handle's drop handler destroyed the
            // handle while it still ran.
            failOnWarning(/invalid context|ListItemDragHandle/)
            const page = loader.item
            page.cfg_snippets = JSON.stringify([
                {id:"a", title:"First", text:"body"},
                {id:"b", title:"Second", text:"body"},
                {id:"c", title:"Third", text:"body"},
                {id:"d", title:"Fourth", text:"body"}
            ])
            const list = findChild(page, "settingsSnippetList")
            tryCompare(list, "count", 4)
            // Rows are created once the page has been laid out.
            tryVerify(function() { return list.itemAtIndex(3) !== null })
            const rowHeight = list.itemAtIndex(2).height
            const dragged = findChild(list.itemAtIndex(2), "settingsSnippetRow")
            const handle = findChild(list.itemAtIndex(2), "reorderHandle")
            verify(dragged !== null && handle !== null)
            waitForItemPolished(handle)
            const start = handle.mapToItem(list, handle.width / 2, handle.height / 2)
            const target = list.itemAtIndex(0).mapToItem(list, 0, list.itemAtIndex(0).height / 2).y
            mousePress(list, start.x, start.y)
            for (let y = start.y; y >= target; y -= 4) {
                mouseMove(list, start.x, y)
                // The row being dragged keeps its height and stays alive.
                compare(dragged.height, rowHeight)
                compare(page.snippetModel.snippets.map(function(s) { return s.id }), ["a", "b", "c", "d"])
            }
            mouseMove(list, start.x, target)
            mouseRelease(list, start.x, target)
            tryVerify(function() { return page.snippetModel.snippets.map(function(s) { return s.id }).join() === "c,a,b,d" }, 2000,
                      "order " + page.snippetModel.snippets.map(function(s) { return s.id }).join())
            // Every row is back in the list at its own height, in order.
            for (let index = 0; index < 4; ++index) {
                const row = list.itemAtIndex(index)
                verify(row !== null)
                const content = findChild(row, "settingsSnippetRow")
                tryVerify(function() { return content.parent === row && Math.abs(content.y) < 0.5 }, 2000,
                          "row " + index + " content at " + content.y + " in " + content.parent)
                compare(content.height, row.height)
            }
            // Dropping a row where it started changes nothing.
            const again = findChild(list.itemAtIndex(1), "reorderHandle")
            const from = again.mapToItem(list, again.width / 2, again.height / 2)
            mousePress(list, from.x, from.y)
            mouseMove(list, from.x, from.y - 4)
            mouseMove(list, from.x, from.y)
            mouseRelease(list, from.x, from.y)
            wait(50)
            compare(page.snippetModel.snippets.map(function(s) { return s.id }), ["c", "a", "b", "d"])
            page.cfg_snippets = localSnippets
        }

        // The share dialog's own buttons must stay above its Cancel footer,
        // and the whole dialog inside the settings page.
        function test_shareDialogFitsItsContent() {
            const page = loader.item
            page.sharedLibraryBackend = fake
            const button = findChild(page, "shareLibraryButton")
            tryVerify(function() { return button.visible && button.enabled })
            mouseClick(button)
            const dialog = findChild(page, "shareLibraryDialog")
            tryVerify(function() { return dialog.opened })
            const footer = dialog.footer
            verify(footer !== null)
            const footerTop = footer.mapToItem(page, 0, 0).y
            for (const name of ["libraryNameField", "createLibraryButton", "joinLibraryButton"]) {
                const item = findChild(page, name)
                waitForItemPolished(item)
                const bottom = item.mapToItem(page, 0, item.height).y
                verify(bottom <= footerTop + 0.5,
                       name + " ends at " + bottom + " below the footer top " + footerTop
                       + " (dialog height " + dialog.height + ", implicit " + dialog.implicitHeight
                       + ", content implicit " + dialog.implicitContentHeight + ")")
            }
            const frame = dialog.background
            const top = frame.mapToItem(page, 0, 0).y
            const bottom = frame.mapToItem(page, 0, frame.height).y
            verify(top >= -0.5 && bottom <= page.height + 0.5,
                   "dialog spans " + top + "–" + bottom + " in a page of height " + page.height)
            dialog.close()
        }

        function collectLabels(item, labels) {
            for (const child of item.children) {
                if (!child.visible)
                    continue
                if (child instanceof Label && child.text !== "")
                    labels.push(child)
                collectLabels(child, labels)
            }
            if (item.contentItem && item.contentItem !== item && item.children.indexOf(item.contentItem) < 0)
                collectLabels(item.contentItem, labels)
        }

        function test_unavailableLibraryBlocksWrites() {
            const page = loader.item
            page.listBackend = null
            page.cfg_sharedLibrary = "team"
            compare(page.snippetModel.count, 0)
            verify(!page.storeWritable)
            verify(!findChild(page, "addSnippetButton").enabled)
            tryCompare(findChild(page, "settingsLibraryStatus"), "visible", true)
            compare(page.cfg_snippets, localSnippets)
        }
    }
}
