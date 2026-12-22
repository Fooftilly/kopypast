/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

// The settings page follows snippets changed in the popup while it is open.
TestCase {
    name: "LocalSnippetsSync"

    // The popup and the page edit through the same model.
    Local.SnippetModel { id: popup }
    Local.SnippetModel { id: page }
    Local.LocalSnippetsSync { id: sync }

    function init() {
        const start = JSON.stringify([
            { id: "a", title: "A", text: "a" },
            { id: "b", title: "B", text: "b", usageCount: 2, lastUsedAt: 1000 },
            { id: "c", title: "C", text: "c" }
        ])
        popup.loadFromConfig(start)
        page.loadFromConfig(start)
        sync.saved = start
        sync.conflict = false
    }

    function follow() {
        page.loadFromConfig(sync.follow(popup.configValue, page.configValue))
        verify(page.configurationValid)
    }

    function titles(store) {
        return store.snippets.map(function(record) { return record.title }).join()
    }

    function record(store, id) {
        return store.get(store.indexOfId(id))
    }

    function test_unchangedPageTakesEverything() {
        verify(popup.append({ title: "D", text: "d" }))
        verify(popup.remove(0))
        verify(popup.recordUse("b"))
        follow()
        compare(page.configValue, popup.configValue)
        verify(!sync.conflict)
        // Still without changes of its own, so it keeps following.
        verify(popup.move(0, 1))
        follow()
        compare(page.configValue, popup.configValue)
    }

    function test_differentChangesAreMerged() {
        verify(page.set(0, { title: "A edited", text: "a" }))
        verify(page.append({ title: "From page", text: "p" }))
        verify(page.remove(page.indexOfId("c")))
        verify(popup.append({ title: "From popup", text: "q" }))
        verify(popup.setFavorite("a", true))
        verify(popup.recordUse("b"))
        follow()
        compare(titles(page), "A edited,B,From popup,From page")
        verify(record(page, "a").favorite)
        compare(record(page, "b").usageCount, 3)
        compare(record(page, "b").lastUsedAt, record(popup, "b").lastUsedAt)
        verify(!sync.conflict)

        // Later changes are compared with the latest saved value.
        verify(popup.remove(popup.indexOfId("b")))
        verify(popup.recordUse("a"))
        follow()
        compare(titles(page), "A edited,From popup,From page")
        compare(record(page, "a").usageCount, 1)
        verify(!sync.conflict)
    }

    function test_deletionsAndUsesDoNotConflict() {
        verify(page.remove(1))
        verify(popup.recordUse("b"))
        follow()
        compare(titles(page), "A,C")
        verify(!sync.conflict)
    }

    function test_pageOrderIsKept() {
        verify(page.move(2, 0))
        verify(popup.append({ title: "D", text: "d" }))
        verify(popup.recordUse("a"))
        follow()
        compare(titles(page), "C,A,B,D")
        compare(record(page, "a").usageCount, 1)
        verify(!sync.conflict)
        verify(popup.move(1, 0))
        follow()
        compare(titles(page), "C,A,B,D")
        verify(sync.conflict)
    }

    // New snippets stay where they were put, whichever side's order is used.
    function test_placedAdditionsKeepTheirPlace() {
        verify(page.append({ title: "First", text: "f" }))
        verify(page.move(3, 0))
        verify(page.append({ title: "Inner", text: "i" }))
        verify(page.move(4, 2))
        verify(page.append({ title: "Last", text: "l" }))
        verify(popup.append({ title: "D", text: "d" }))
        verify(popup.recordUse("a"))
        follow()
        compare(titles(page), "First,A,Inner,B,C,D,Last")
        verify(!sync.conflict)
        verify(popup.recordUse("a"))
        follow()
        compare(titles(page), "First,A,Inner,B,C,D,Last")

        init()
        verify(page.move(2, 0))
        verify(popup.append({ title: "D", text: "d" }))
        verify(popup.move(3, 1))
        follow()
        compare(titles(page), "C,A,D,B")
        verify(!sync.conflict)
    }

    function test_sameFieldConflicts() {
        verify(page.set(0, { title: "Page", text: "a" }))
        verify(popup.set(0, { title: "Popup", text: "changed" }))
        follow()
        compare(record(page, "a").title, "Page")
        compare(record(page, "a").text, "changed")
        verify(sync.conflict)
        // It stays announced until the page is saved.
        verify(popup.recordUse("b"))
        follow()
        verify(sync.conflict)
        popup.loadFromConfig(page.configValue)
        follow()
        verify(!sync.conflict)
        compare(sync.saved, page.configValue)
    }

    function test_editWinsOverDeletion() {
        verify(page.set(0, { title: "Kept", text: "a" }))
        verify(popup.remove(0))
        follow()
        verify(page.indexOfId("a") >= 0)
        verify(sync.conflict)

        init()
        verify(page.remove(0))
        verify(popup.set(0, { title: "Edited in popup", text: "a" }))
        follow()
        compare(record(page, "a").title, "Edited in popup")
        verify(sync.conflict)
    }

    function test_sameChangeOnBothSides() {
        verify(page.set(0, { title: "Same", text: "a" }))
        verify(popup.set(0, { title: "Same", text: "a" }))
        follow()
        compare(page.configValue, popup.configValue)
        verify(!sync.conflict)
    }

    function test_unreadableDataKeepsThePage() {
        verify(page.set(0, { title: "Page", text: "a" }))
        const pending = page.configValue
        compare(sync.follow("{broken", pending), pending)
        verify(sync.conflict)
    }

    function test_mergeOverTheSizeLimitKeepsThePage() {
        const large = "x".repeat(600 * 1024)
        verify(page.append({ title: "Page", text: large }))
        verify(popup.append({ title: "Popup", text: large }))
        const pending = page.configValue
        follow()
        compare(page.configValue, pending)
        verify(sync.conflict)
    }

    // Snippets saved before IDs existed get the same IDs on both sides.
    function test_legacyRecordsWithoutIds() {
        const legacy = '[{"title":"One","text":"1"},{"title":"Two","text":"2"}]'
        popup.loadFromConfig(legacy)
        page.loadFromConfig(legacy)
        sync.saved = legacy
        verify(page.set(0, { title: "One edited", text: "1" }))
        verify(popup.incrementUsage(1))
        follow()
        compare(titles(page), "One edited,Two")
        compare(page.get(1).usageCount, 1)
        verify(!sync.conflict)
    }
}
