/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui/snippetsort.js" as SnippetSort

// The sort module's own boundary: explicit records in, a new order out.
TestCase {
    name: "SnippetSortModule"

    function ids(records) {
        return records.map(function(item) { return item.id })
    }

    readonly property var records: [
        { id: "a", title: "beta", usageCount: 2, lastUsedAt: null, createdAt: 10, favorite: false },
        { id: "b", title: "Alpha", usageCount: 5, lastUsedAt: 300, createdAt: null, favorite: false },
        { id: "c", title: "alpha", usageCount: 5, lastUsedAt: 300, createdAt: 30, favorite: false },
        { id: "d", title: "Zeta", usageCount: 0, lastUsedAt: 100, createdAt: 20, favorite: true },
        { id: "e", title: "eclair", usageCount: 0, lastUsedAt: null, createdAt: 30, favorite: true }
    ]

    function test_modes() {
        compare(ids(SnippetSort.sortRecords(records, SnippetSort.MANUAL)), ["d", "e", "a", "b", "c"])
        compare(ids(SnippetSort.sortRecords(records, SnippetSort.USAGE)), ["d", "e", "b", "c", "a"])
        compare(ids(SnippetSort.sortRecords(records, SnippetSort.RECENT_USE)), ["d", "e", "b", "c", "a"])
        compare(ids(SnippetSort.sortRecords(records, SnippetSort.RECENTLY_CREATED)), ["e", "d", "c", "a", "b"])
        compare(ids(SnippetSort.sortRecords(records, SnippetSort.ALPHABETICAL)), ["e", "d", "b", "c", "a"])
    }

    function test_legacyBooleanModes() {
        // Older callers pass a boolean for "sort by usage".
        compare(ids(SnippetSort.sortRecords(records, false)), ["d", "e", "a", "b", "c"])
        compare(ids(SnippetSort.sortRecords(records, true)), ["d", "e", "b", "c", "a"])
        compare(ids(SnippetSort.sortRecords(records, 99)), ["d", "e", "a", "b", "c"])
    }

    function test_doesNotModifyInput() {
        const input = records.slice()
        const before = JSON.stringify(input)
        const sorted = SnippetSort.sortRecords(input, SnippetSort.ALPHABETICAL)
        verify(sorted !== input)
        compare(JSON.stringify(input), before)
        compare(SnippetSort.sortRecords([], SnippetSort.USAGE), [])
    }
}
