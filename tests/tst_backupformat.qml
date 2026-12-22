/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

TestCase {
    name: "BackupFormat"
    Local.BackupFormat { id: codec }
    Local.SnippetModel { id: source }
    Local.SnippetModel { id: target }

    function init() {
        source.loadFromConfig("[]")
        target.loadFromConfig("[]")
    }

    function test_roundTrip() {
        source.append({title: "α", text: "  <b>literal</b>\n\tčćž 日本語"})
        const id = source.get(0).id
        source.setFavorite(id, true)
        source.recordUse(id)
        const exported = codec.encode(source.snippets)
        const envelope = JSON.parse(exported)
        compare(envelope.format, "io.github.fooftilly.kopypast")
        compare(envelope.version, 1)
        const decoded = codec.decode(exported)
        compare(decoded.status, "ok")
        compare(target.restoreBackup(decoded.content, 50, decoded.preserveIdentity).status, "restored")
        compare(target.snippets, source.snippets)
    }

    // These would not survive a text field as they are.
    function test_specialSpacesAreEscaped() {
        const records = [{id:"a", title:"10\u00a0km", text:"one\u2028two\u2029three\u202ffour\r\n", usageCount:0, isNew:false,
            favorite:false, createdAt:null, lastUsedAt:null, category:"", tags:["a\u00a0b"]}]
        const exported = codec.encode(records)
        verify(!/[\u00a0\u2028\u2029]/.test(exported))
        const decoded = codec.decode(exported)
        compare(decoded.status, "ok")
        compare(JSON.parse(decoded.content), records)
        // An older backup file, with the characters as they are.
        const older = JSON.stringify({format: codec.format, version: 1, snippets: records})
        verify(older.includes("\u2028"))
        compare(JSON.parse(codec.decode(codec.escapeSpaces(older)).content), records)
    }

    function test_distinctIdentitiesAndRepeatRestore() {
        source.append({title:"Same", text:"body", category:"Work"})
        source.append({title:"Same", text:"body", category:"Personal"})
        source.setFavorite(source.get(1).id, true)
        const decoded = codec.decode(codec.encode(source.snippets))
        verify(decoded.preserveIdentity)
        compare(target.restoreBackup(decoded.content, 50, decoded.preserveIdentity).status, "restored")
        compare(target.snippets, source.snippets)
        target.recordUse(target.get(0).id)
        const before = target.configValue
        compare(target.restoreBackup(decoded.content, 50, decoded.preserveIdentity).status, "duplicates")
        compare(target.configValue, before)
    }

    function test_identityConflictIsAtomic() {
        target.loadFromConfig('[{"id":"a","title":"Current","text":"body"}]')
        const before = target.configValue
        const decoded = codec.decode(codec.encode([
            {id:"new", title:"New", text:"new"},
            {id:"a", title:"Old", text:"body"}
        ]))
        compare(target.restoreBackup(decoded.content, 50, decoded.preserveIdentity).status, "id-conflict")
        compare(target.configValue, before)
        const duplicate = codec.decode(codec.encode([
            {id:"new", title:"One", text:"body"},
            {id:"new", title:"Two", text:"body"}
        ]))
        compare(target.restoreBackup(duplicate.content, 50, duplicate.preserveIdentity).status, "invalid-record")
        const missing = codec.decode(codec.encode([{title:"No ID", text:"body"}]))
        compare(target.restoreBackup(missing.content, 50, missing.preserveIdentity).status, "invalid-record")
        compare(target.configValue, before)
    }

    function test_legacy() {
        const raw = '[{"title":"Legacy","text":"body"}]'
        const result = codec.decode(raw)
        compare(result.status, "ok")
        compare(result.content, raw)
        compare(target.restoreBackup(result.content, 50, result.preserveIdentity).status, "restored")
        compare(target.get(0).title, "Legacy")
    }

    function test_invalidEnvelope_data() {
        return [
            {tag: "malformed", raw: "[", status: "invalid-format"},
            {tag: "null", raw: "null", status: "invalid-format"},
            {tag: "wrong-format", raw: '{"format":"other","version":1,"snippets":[]}', status: "invalid-format"},
            {tag: "future", raw: '{"format":"io.github.fooftilly.kopypast","version":2,"snippets":[]}', status: "unsupported-version"},
            {tag: "string-version", raw: '{"format":"io.github.fooftilly.kopypast","version":"1","snippets":[]}', status: "invalid-format"},
            {tag: "missing-version", raw: '{"format":"io.github.fooftilly.kopypast","snippets":[]}', status: "invalid-format"},
            {tag: "fractional-version", raw: '{"format":"io.github.fooftilly.kopypast","version":1.5,"snippets":[]}', status: "invalid-format"},
            {tag: "negative-version", raw: '{"format":"io.github.fooftilly.kopypast","version":-1,"snippets":[]}', status: "invalid-format"},
            {tag: "missing-records", raw: '{"format":"io.github.fooftilly.kopypast","version":1}', status: "invalid-format"},
            {tag: "not-array", raw: '{"format":"io.github.fooftilly.kopypast","version":1,"snippets":{}}', status: "invalid-format"}
        ]
    }

    function test_invalidEnvelope(data) {
        compare(codec.decode(data.raw).status, data.status)
    }

    function test_modelValidationAndCapacity() {
        target.append({title: "Existing", text: "body"})
        const before = target.configValue
        const invalid = codec.decode(codec.encode([{title: "valid", text: "body"}, null]))
        compare(invalid.status, "ok")
        compare(target.restoreBackup(invalid.content, 50, invalid.preserveIdentity).status, "invalid-record")
        compare(target.configValue, before)
        const decoded = codec.decode(codec.encode([target.get(0), {id:"second", title: "Second", text: "two"}, {id:"third", title: "Third", text: "three"}]))
        const result = target.restoreBackup(decoded.content, 2, decoded.preserveIdentity)
        compare(result.status, "partial")
        compare(result.count, 1)
        compare(result.duplicates, 1)
        compare(target.count, 2)
    }
}
