/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
.pragma library

// Three-way merge of validated snippet records by ID: base is the common
// ancestor, mine the settings page's list and theirs the widget's.

// Fields the user edits. The others are counters and dates, for which the
// widget's value wins without a conflict.
var editable = ["title", "text", "category", "tags", "favorite"]

function same(left, right) {
    return JSON.stringify(left) === JSON.stringify(right)
}

function byId(records) {
    var map = new Map()
    records.forEach(function(record) { map.set(record.id, record) })
    return map
}

function edited(record, base) {
    return editable.some(function(field) { return !same(record[field], base[field]) })
}

// Returns { records, conflict }. In a conflict an edit wins over a deletion,
// and mine wins over another edit of the same field.
function merge(base, mine, theirs) {
    var bases = byId(base)
    var mines = byId(mine)
    var others = byId(theirs)
    var conflict = false

    function mergeRecord(id) {
        var original = bases.get(id)
        var left = mines.get(id)
        var right = others.get(id)
        if (left && right) {
            var record = Object.assign({}, right)
            for (var field in left) {
                var changedHere = !original || !same(left[field], original[field])
                var changedThere = !original || !same(right[field], original[field])
                if (!changedHere || same(left[field], right[field]))
                    continue
                if (changedThere) {
                    if (editable.indexOf(field) < 0)
                        continue
                    conflict = true
                }
                record[field] = left[field]
            }
            return record
        }
        var remaining = left || right
        if (!original)
            return remaining
        // Deleted on one side: gone, unless the other side edited it.
        if (!edited(remaining, original))
            return null
        conflict = true
        return remaining
    }

    // Use the page's order only if it moved something.
    function order(records) {
        return records.map(function(record) { return record.id }).filter(function(id) {
            return bases.has(id) && mines.has(id) && others.has(id)
        })
    }
    var movedHere = !same(order(mine), order(base))
    if (movedHere && !same(order(theirs), order(base)) && !same(order(mine), order(theirs)))
        conflict = true
    var ids = new Set()
    var lists = movedHere ? [mine, theirs] : [theirs, mine]
    lists.forEach(function(records) {
        records.forEach(function(record) { ids.add(record.id) })
    })

    var merged = []
    ids.forEach(function(id) {
        var record = mergeRecord(id)
        if (record)
            merged.push(record)
    })
    return { records: merged, conflict: conflict }
}
