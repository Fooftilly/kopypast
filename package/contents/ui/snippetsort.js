/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
.pragma library

// Sort modes: 0 manual, 1 usage, 2 recent use, 3 recently created,
// 4 alphabetical. Favorites remain first in every mode, unknown dates sort
// last and the input (manual) order breaks every tie. Returns a new array;
// the input is never modified.
var MANUAL = 0
var USAGE = 1
var RECENT_USE = 2
var RECENTLY_CREATED = 3
var ALPHABETICAL = 4

function compareDates(a, b) {
    if (a === b)
        return 0
    if (a === null)
        return 1
    if (b === null)
        return -1
    return b - a
}

function sortRecords(records, sortMode) {
    var mode = Number(sortMode)
    var favorites = []
    var others = []
    for (var i = 0; i < records.length; i++) {
        var record = { item: records[i], index: i }
        if (mode === ALPHABETICAL)
            record.titleKey = record.item.title.normalize("NFC").toLocaleLowerCase()
        if (record.item.favorite)
            favorites.push(record)
        else
            others.push(record)
    }

    function compareRecords(a, b) {
        var result = 0
        switch (mode) {
        case USAGE:
            result = b.item.usageCount - a.item.usageCount
            break
        case RECENT_USE:
            result = compareDates(a.item.lastUsedAt, b.item.lastUsedAt)
            break
        case RECENTLY_CREATED:
            result = compareDates(a.item.createdAt, b.item.createdAt)
            break
        case ALPHABETICAL:
            result = a.titleKey.localeCompare(b.titleKey)
            break
        }
        return result || a.index - b.index
    }

    if (mode >= USAGE && mode <= ALPHABETICAL) {
        favorites.sort(compareRecords)
        others.sort(compareRecords)
    }
    return favorites.concat(others).map(function(record) { return record.item })
}
