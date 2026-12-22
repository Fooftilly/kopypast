/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

// A restore writes a missing or damaged shared library again.
TestCase {
    id: test
    name: "LibraryRepair"

    readonly property string backup: '[{"id":"b","title":"Backup","text":"body"}]'

    // Stand-in for the native backend, with one library.
    QtObject {
        id: fake
        property string watchedLibrary: ""
        // null when missing.
        property var file: null
        property int writes: 0
        // A longer text is too large, as for the native module.
        property int maximum: 10000
        signal snapshotChanged(string name)
        function readSnapshot(name) {
            return file === null ? {status:"missing"} : Object.assign({}, file)
        }
        function write(text) {
            writes++
            file = {status:"ok", text:text, revision:"w" + writes}
            return {status:"ok", revision:file.revision}
        }
        function create(name, text) {
            if (text.length > maximum)
                return {status:"too-large"}
            return file === null ? write(text) : {status:"exists"}
        }
        function commit(name, revision, text) {
            if (text.length > maximum)
                return {status:"too-large"}
            if (file === null || file.status !== "ok")
                return readSnapshot(name)
            return file.revision === revision ? write(text) : {status:"conflict"}
        }
        function replaceDamaged(name, revision, text) {
            if (text.length > maximum)
                return {status:"too-large"}
            return file !== null && file.revision === revision ? write(text) : {status:"conflict"}
        }
        function watchLibrary(name) { watchedLibrary = name; return true }
        function stopWatching() { watchedLibrary = "" }
    }

    // An older native module, which cannot replace a damaged file.
    QtObject {
        id: older
        function readSnapshot(name) { return {status:"invalid-format", text:"broken"} }
    }

    Local.LibraryStorageRouter { id: router; backend: fake }
    Local.LibraryStorageRouter { id: olderRouter; backend: older }
    Local.BackupFormat { id: codec }

    function init() {
        router.leaveLibrary()
        fake.file = null
        fake.writes = 0
    }

    function restore() {
        return router.activeStore.restoreBackup(backup, 50, true, {repair: router.recoverable})
    }

    function titles() {
        return JSON.parse(fake.file.text).snippets.map(function(record) { return record.title })
    }

    function test_restoreWritesTheLibraryAgain_data() {
        return [
            {tag:"missing", file:null, status:"missing", recovery:""},
            {tag:"format", file:{status:"invalid-format", text:"broken", revision:"d"}, status:"invalid-format", recovery:"broken"},
            {tag:"encoding", file:{status:"invalid-utf8", revision:"d"}, status:"invalid-utf8", recovery:""},
            {tag:"size", file:{status:"too-large", revision:"d"}, status:"too-large", recovery:""},
            // The backend accepts this file; only the records are invalid.
            {tag:"record", file:{status:"ok", text:"{}", revision:"d"}, status:"invalid-record", recovery:"{}"}
        ]
    }

    function test_restoreWritesTheLibraryAgain(data) {
        fake.file = data.file
        verify(!router.restoreSelection("team"))
        compare(router.status, data.status)
        compare(router.recoveryText, data.recovery)
        verify(router.recoverable)
        verify(!router.writable)
        verify(router.watching)

        // Ordinary changes stay blocked.
        verify(!router.activeStore.append({title:"New", text:"body"}))
        compare(fake.writes, 0)

        compare(restore().status, "restored")
        compare(fake.writes, 1)
        compare(titles(), ["Backup"])
        compare(router.status, "ready")
        compare(router.recoveryText, "")
        verify(!router.recoverable)
        verify(router.watching)
        verify(router.activeStore.append({title:"New", text:"body"}))
        compare(titles(), ["Backup", "New"])
    }

    // Another widget, such as the settings page, repairs the library.
    function test_repairElsewhereUnblocks_data() {
        return test_restoreWritesTheLibraryAgain_data()
    }

    function test_repairElsewhereUnblocks(data) {
        fake.file = data.file
        verify(!router.restoreSelection("team"))
        fake.snapshotChanged("team")
        compare(router.status, data.status)
        verify(!router.writable)

        fake.write(codec.encode(JSON.parse(backup)))
        fake.snapshotChanged("team")
        compare(router.status, "ready")
        compare(router.recoveryText, "")
        verify(router.writable)
        compare(router.activeStore.get(0).title, "Backup")
    }

    function test_damageWhileOpenIsRepairedElsewhere() {
        fake.write(codec.encode(JSON.parse(backup)))
        verify(router.restoreSelection("team"))
        fake.file = {status:"invalid-format", text:"broken", revision:"d"}
        fake.snapshotChanged("team")
        compare(router.status, "invalid-format")
        compare(router.activeStore.count, 1)
        fake.write(codec.encode([]))
        fake.snapshotChanged("team")
        compare(router.status, "ready")
        compare(router.activeStore.count, 0)
    }

    function test_failedChangeStaysBlocked() {
        // The refused change is not saved, so only the user may go on.
        fake.write(codec.encode(JSON.parse(backup)))
        verify(router.restoreSelection("team"))
        fake.write(codec.encode([]))
        verify(!router.activeStore.append({title:"New", text:"body"}))
        compare(router.status, "conflict")
        fake.snapshotChanged("team")
        compare(router.status, "conflict")
        verify(!router.writable)
    }

    function test_changeRefusedByDamageStaysBlocked_data() {
        return [
            {tag:"missing", file:null, status:"missing"},
            {tag:"damaged", file:{status:"invalid-format", text:"broken", revision:"d"}, status:"invalid-format"}
        ]
    }

    // The change found the damage before a notification did.
    function test_changeRefusedByDamageStaysBlocked(data) {
        fake.write(codec.encode(JSON.parse(backup)))
        verify(router.restoreSelection("team"))
        fake.file = data.file
        verify(!router.activeStore.append({title:"New", text:"body"}))
        compare(router.status, data.status)
        fake.write(codec.encode([]))
        fake.snapshotChanged("team")
        compare(router.status, data.status)
        verify(!router.writable)
        // Refresh acknowledges it.
        verify(router.refresh())
        verify(router.writable)
    }

    function test_tooLargeChangeKeepsTheLibrary() {
        fake.write(codec.encode(JSON.parse(backup)))
        verify(router.restoreSelection("team"))
        verify(!router.activeStore.append({title:"Large", text:"x".repeat(fake.maximum)}))
        compare(router.rejectedChange, "too-large")
        compare(router.status, "ready")
        verify(router.writable)
        compare(titles(), ["Backup"])
        verify(router.activeStore.append({title:"Small", text:"body"}))
        compare(router.rejectedChange, "")
        compare(titles(), ["Backup", "Small"])

        verify(!router.activeStore.append({title:"Large", text:"x".repeat(fake.maximum)}))
        router.leaveLibrary()
        compare(router.rejectedChange, "")
    }

    function test_tooLargeRestoreCanBeRepeated_data() {
        return test_changeRefusedByDamageStaysBlocked_data()
    }

    // Another backup can still repair the library.
    function test_tooLargeRestoreCanBeRepeated(data) {
        fake.file = data.file
        verify(!router.restoreSelection("team"))
        const large = JSON.stringify([{id:"l", title:"Large", text:"x".repeat(fake.maximum)}])
        compare(router.activeStore.restoreBackup(large, 50, true, {repair: true}).status, "write-failed")
        compare(router.rejectedChange, "too-large")
        compare(router.status, data.status)
        verify(router.recoverable)
        compare(restore().status, "restored")
        compare(router.rejectedChange, "")
        verify(router.writable)
    }

    function test_fileThatBecameTooLargeIsBlocked() {
        // The same status, but for the file.
        fake.write(codec.encode(JSON.parse(backup)))
        verify(router.restoreSelection("team"))
        fake.file = {status:"too-large", revision:"d"}
        verify(!router.activeStore.append({title:"New", text:"body"}))
        compare(router.status, "too-large")
        compare(router.rejectedChange, "")
        verify(!router.writable)
    }

    function test_historyRestoreRepairs() {
        fake.file = {status:"invalid-format", text:"broken", revision:"d"}
        verify(!router.restoreSelection("team"))
        compare(router.activeStore.replaceFromBackup(backup, 50).status, "replaced")
        compare(titles(), ["Backup"])
        verify(router.writable)
    }

    function test_loadedSnippetsAreKept() {
        // The file is damaged while its snippets are still loaded, and the
        // backup has nothing new.
        fake.file = {status:"ok", text:codec.encode(JSON.parse(backup)), revision:"r"}
        verify(router.restoreSelection("team"))
        fake.file = {status:"invalid-format", text:"broken", revision:"d"}
        verify(!router.refresh())
        compare(router.activeStore.count, 1)
        compare(restore().status, "restored")
        compare(titles(), ["Backup"])
        verify(router.writable)
    }

    function test_fullLibraryIsRepaired() {
        // The loaded snippets reach the limit and the backup has another.
        fake.write(codec.encode([{id:"a", title:"One", text:"1"}, {id:"c", title:"Two", text:"2"}]))
        verify(router.restoreSelection("team"))
        fake.file = {status:"invalid-format", text:"broken", revision:"d"}
        verify(!router.refresh())
        const result = router.activeStore.restoreBackup(backup, 2, true, {repair: router.recoverable})
        compare(result.status, "partial")
        compare(result.count, 0)
        compare(titles(), ["One", "Two"])
        verify(router.writable)
        // Without a repair the limit still refuses it.
        compare(router.activeStore.restoreBackup(backup, 2, true, {repair: router.recoverable}).status, "limit")
    }

    function test_otherChangesAreNotOverwritten() {
        // Another widget repaired or changed the file first.
        fake.file = {status:"invalid-format", text:"broken", revision:"d"}
        verify(!router.restoreSelection("team"))
        fake.file = {status:"ok", text:"other", revision:"other"}
        compare(restore().status, "write-failed")
        compare(router.status, "conflict")
        verify(!router.recoverable)
        compare(fake.file.text, "other")

        fake.file = null
        verify(!router.refresh())
        fake.file = {status:"ok", text:"created", revision:"created"}
        compare(restore().status, "write-failed")
        compare(router.status, "conflict")
        compare(fake.file.text, "created")
    }

    function test_healthyLibraryRefusesAStaleRestore() {
        fake.file = {status:"ok", text:codec.encode([]), revision:"r"}
        verify(router.restoreSelection("team"))
        verify(!router.recoverable)
        fake.file = {status:"ok", text:"newer", revision:"newer"}
        compare(restore().status, "write-failed")
        compare(router.status, "conflict")
        compare(restore().status, "write-failed")
        compare(router.activeStore.replaceFromBackup(backup, 50).status, "write-failed")
        compare(fake.file.text, "newer")
        compare(fake.writes, 0)
    }

    function test_olderModuleStaysBlocked() {
        verify(!olderRouter.restoreSelection("team"))
        compare(olderRouter.recoveryText, "broken")
        verify(!olderRouter.recoverable)
        compare(olderRouter.activeStore.replaceFromBackup(backup, 50).status, "write-failed")
    }
}
