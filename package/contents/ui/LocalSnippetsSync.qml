/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import "snippetmerge.js" as SnippetMerge

// Keeps the settings page's pending snippets in step with the widget's saved
// ones. Plasma copies the saved value into the page once and writes the whole
// value back on Apply or OK, although the popup may have changed it meanwhile.
Item {
    id: sync
    visible: false

    // The widget's saved value that the page's pending value is based on.
    property string saved: "[]"
    // Both sides changed the same thing, or could not be merged. The page's
    // value then replaces the widget's on Apply, so the page has to say so.
    property bool conflict: false

    // Only for its record validation and size budget; it stores nothing.
    SnippetModel { id: codec }

    function parse(config) {
        try {
            const records = codec.normalizeRecords(JSON.parse(config || "[]"))
            return records === null ? null : codec.normalizeIds(records)
        } catch (error) {
            return null
        }
    }

    // The saved value became current while the page holds pending. Returns
    // what the page should hold now.
    function follow(current, pending) {
        const base = saved
        saved = current
        // Saved by this page, or the page has no changes of its own.
        if (current === pending || pending === base) {
            conflict = false
            return current
        }
        const records = [parse(base), parse(pending), parse(current)]
        if (records.indexOf(null) >= 0) {
            conflict = true
            return pending
        }
        const merged = SnippetMerge.merge(records[0], records[1], records[2])
        const serialized = JSON.stringify(merged.records)
        if (!codec.fitsLocalConfigBudget(serialized)) {
            conflict = true
            return pending
        }
        // An earlier conflict stays until the page is saved.
        conflict = conflict || merged.conflict
        return serialized === JSON.stringify(records[2]) ? current : serialized
    }
}
