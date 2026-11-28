/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local
import "../package/contents/ui/snippetsearch.js" as SnippetSearch

// The search module's own boundary: explicit records in, matches out.
TestCase {
    name: "SnippetSearchModule"

    Local.SnippetModel { id: store }

    function record(id, title, text, category = "", tags = []) {
        return { id: id, title: title, text: text, category: category, tags: tags, favorite: false }
    }

    function ids(records) {
        return records.map(function(item) { return item.id })
    }

    function test_queryWords() {
        compare(SnippetSearch.queryWords("   "), [])
        compare(SnippetSearch.queryWords("  Čaša  GIT "), ["casa", "git"])
    }

    function test_filterKeepsInputOrderAndSplitsApproximate() {
        const records = [
            record("z", "Deploy", "body"),
            record("y", "Deplyo notes", "body"),
            record("x", "Other", "nothing")
        ]
        const before = JSON.stringify(records)
        const words = SnippetSearch.queryWords("deplyo")
        const strict = SnippetSearch.filter(records, words, false, SnippetSearch.createCache())
        compare(ids(strict.exact), ["y"])
        compare(strict.approximate, [])
        const fuzzy = SnippetSearch.filter(records, words, true, SnippetSearch.createCache())
        compare(ids(fuzzy.exact), ["y"])
        compare(ids(fuzzy.approximate), ["z"])
        // Query helpers never change the records they are given.
        compare(JSON.stringify(records), before)
    }

    function test_metadataMatches() {
        const records = [
            record("c", "One", "body", "Wörk"),
            record("t", "Two", "body", "", ["Réview"]),
            record("n", "Three", "body")
        ]
        const cache = SnippetSearch.createCache()
        compare(ids(SnippetSearch.filter(records, ["work"], false, cache).exact), ["c"])
        compare(ids(SnippetSearch.filter(records, ["review"], false, cache).exact), ["t"])
    }

    function test_cacheReusesAndRevalidatesEntries() {
        const cache = SnippetSearch.createCache()
        const first = record("a", "Alpha", "body")
        compare(ids(SnippetSearch.filter([first], ["alpha"], false, cache).exact), ["a"])
        compare(cache.size, 1)
        const entry = cache.entries["a"]
        SnippetSearch.filter([first], ["alpha"], false, cache)
        verify(cache.entries["a"] === entry)

        // Same ID with edited fields, as after an edit, an import, an
        // external reload or a switch to another library.
        for (const changed of [
                record("a", "Beta", "body"),
                record("a", "Alpha", "changed body"),
                record("a", "Alpha", "body", "Cat"),
                record("a", "Alpha", "body", "", ["tag"])]) {
            SnippetSearch.filter([changed], ["alpha"], false, cache)
            verify(cache.entries["a"] !== entry)
            compare(cache.size, 1)
        }
        compare(SnippetSearch.filter([record("a", "Beta", "body")], ["alpha"], false, cache).exact, [])
    }

    function test_cachePrunesRemovedRecords() {
        const cache = SnippetSearch.createCache()
        const many = []
        for (let i = 0; i < 40; i++)
            many.push(record("r" + i, "Title " + i, "body"))
        SnippetSearch.filter(many, ["title"], false, cache)
        compare(cache.size, 40)
        // After most records are removed, the next search drops old entries.
        SnippetSearch.filter(many.slice(0, 2), ["title"], false, cache)
        compare(cache.size, 2)
        verify(!("r10" in cache.entries))
    }

    function test_modelCacheFollowsMutations() {
        store.loadFromConfig(JSON.stringify([
            { id: "a", title: "Alpha", text: "body" },
            { id: "b", title: "Beta", text: "body" }
        ]))
        compare(ids(store.getFilteredSnippets(0, "alpha")), ["a"])
        verify(store.set(0, { title: "Gamma", text: "body" }))
        compare(ids(store.getFilteredSnippets(0, "alpha")), [])
        compare(ids(store.getFilteredSnippets(0, "gamma")), ["a"])
        verify(store.remove(0))
        compare(ids(store.getFilteredSnippets(0, "gamma")), [])
        // An external reload reusing an ID with different content.
        store.loadFromConfig(JSON.stringify([{ id: "b", title: "Delta", text: "body" }]))
        compare(ids(store.getFilteredSnippets(0, "beta")), [])
        compare(ids(store.getFilteredSnippets(0, "delta")), ["b"])
        store.clearSearchCache()
        compare(store.searchCache.size, 0)
        compare(ids(store.getFilteredSnippets(0, "delta")), ["b"])
    }
}
