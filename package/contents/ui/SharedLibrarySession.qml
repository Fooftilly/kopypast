/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick

Item {
    id: session
    visible: false
    required property var store
    required property var backend
    property string libraryName: ""
    property string revision: ""
    property string status: "closed"
    property string recoveryText: ""
    readonly property bool writable: status === "ready"
    // Identifies the damaged file, so a restore replaces only that one.
    property string damagedRevision: ""
    // A restore may replace a missing or damaged library, but nothing else
    // may. Older native modules give no revision for a damaged file.
    readonly property bool recoverable: status === "missing" || damagedRevision !== ""
    // A change was refused and not saved. Cleared when the file is read again.
    property bool changeRefused: false
    // Why the last change was not saved although the file is healthy, such as
    // "too-large". The library stays usable.
    property string rejectedChange: ""
    readonly property var damageStatuses: ["invalid-format", "invalid-record", "invalid-utf8", "invalid-utf16", "too-large"]

    BackupFormat { id: codec }

    // This store is dedicated to the shared session. Its owner must bind
    // store.beforeCommit to commitRecords and not mirror it into local config.
    function validatedRecords(text) {
        const decoded = codec.decode(text)
        if (decoded.status !== "ok" || !decoded.preserveIdentity)
            return null
        const records = store.normalizeRecords(JSON.parse(decoded.content))
        if (records === null)
            return null
        const ids = new Set()
        for (const record of records) {
            if (!record.id || ids.has(record.id))
                return null
            ids.add(record.id)
        }
        return records
    }

    function fail(result) {
        status = result.status
        recoveryText = typeof result.text === "string" ? result.text : ""
        damagedRevision = damageStatuses.includes(result.status) && result.revision
            && typeof backend.replaceDamaged === "function" ? result.revision : ""
        return false
    }

    // The native module gives one status for a file it cannot use and for a
    // change it does not accept. If the file is the one last read or damaged
    // as before, the change was at fault.
    function rejectsChange(result) {
        if (!damageStatuses.includes(result.status))
            return false
        const current = backend.readSnapshot(libraryName)
        const unchanged = writable ? current.status === "ok" && current.revision === revision
            : status === "missing" ? current.status === "missing"
            : current.revision === damagedRevision
        if (unchanged)
            rejectedChange = result.status
        return unchanged
    }

    function closeLibrary() {
        status = "closed"
        revision = ""
        libraryName = ""
        recoveryText = ""
        damagedRevision = ""
        changeRefused = false
        rejectedChange = ""
        store.loadFromConfig("[]")
    }

    function openLibrary(name) {
        // Never expose records from another library if the new read fails.
        if (libraryName !== name)
            store.loadFromConfig("[]")
        libraryName = name
        revision = ""
        status = "loading"
        recoveryText = ""
        damagedRevision = ""
        return refresh()
    }

    function refresh() {
        changeRefused = false
        if (!libraryName)
            return fail({status:"invalid-name"})
        if (!backend)
            return fail({status:"unavailable"})
        const result = backend.readSnapshot(libraryName)
        if (result.status !== "ok")
            return fail(result)
        // Ignore directory notifications, lock-file churn and our own
        // completed writes when the revision has not changed.
        if (writable && result.revision === revision)
            return true
        const records = validatedRecords(result.text)
        if (records === null)
            return fail({status:"invalid-record", text:result.text, revision:result.revision})
        // Do not publish an invalid or partially normalized snapshot.
        store.loadFromConfig(JSON.stringify(records))
        rejectedChange = ""
        revision = result.revision
        recoveryText = ""
        damagedRevision = ""
        status = "ready"
        return true
    }

    // Explicit creation from a validated local snapshot. Do not replace an
    // existing library, even if it is empty or damaged.
    function createLibrary(name, records) {
        if (libraryName !== name)
            store.loadFromConfig("[]")
        libraryName = name
        revision = ""
        status = "loading"
        recoveryText = ""
        damagedRevision = ""
        changeRefused = false
        if (!backend)
            return fail({status:"unavailable"})
        const text = codec.encode(records)
        const normalized = validatedRecords(text)
        if (normalized === null)
            return fail({status:"invalid-record"})
        const result = backend.create(name, codec.encode(normalized))
        if (result.status !== "ok")
            return fail(result)
        store.loadFromConfig(JSON.stringify(normalized))
        revision = result.revision
        status = "ready"
        return true
    }

    // restore is true only when the user restores a backup or a snapshot.
    function commitRecords(records, restore = false) {
        if (!backend)
            return false
        if (!writable)
            return restore && recoverable && repair(records)
        const result = backend.commit(libraryName, revision, codec.encode(records))
        if (rejectsChange(result))
            return false
        if (result.status !== "ok") {
            changeRefused = true
            return fail(result)
        }
        revision = result.revision
        rejectedChange = ""
        return true
    }

    // Writes a missing or damaged library again. The native module keeps a
    // copy of the damaged file and refuses if the file changed meanwhile.
    function repair(records) {
        const text = codec.encode(records)
        const result = status === "missing" ? backend.create(libraryName, text)
            : backend.replaceDamaged(libraryName, damagedRevision, text)
        if (rejectsChange(result))
            return false
        if (result.status === "exists")
            return fail({status:"conflict"})
        if (result.status !== "ok")
            return fail(result)
        revision = result.revision
        recoveryText = ""
        damagedRevision = ""
        changeRefused = false
        rejectedChange = ""
        status = "ready"
        return true
    }
}
