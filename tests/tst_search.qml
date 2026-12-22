/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local
import "../package/contents/ui/snippetsearch.js" as SnippetSearch

TestCase {
    name: "SnippetSearch"
    Local.SnippetModel { id: store }

    function init() {
        store.loadFromConfig(JSON.stringify([
            { id: "a", title: "Git review", text: "Inspect pull request\nbefore merge." },
            { id: "b", title: "Git status", text: "Check repository state.", favorite: true },
            { id: "c", title: "Review checklist", text: "Inspect CI and tests.", usageCount: 5 },
            { id: "d", title: "Čaša", text: "日本語 <b>literal</b> $1" },
            { id: "e", title: "C\u030cAS\u030cA", text: "decomposed Unicode" }
        ]))
        verify(store.configurationValid)
    }

    function ids(query, sortByUsage = false) {
        return store.getFilteredSnippets(sortByUsage, query).map(function(item) {
            return item.id
        })
    }

    function test_allTermsAndFields() {
        compare(ids("git merge"), ["a"])
        compare(ids("MERGE git"), ["a"])
        compare(ids(" \tgit   merge\n"), ["a"])
        compare(ids("review inspect"), ["a", "c"])
        compare(ids("review inspect", true), ["c", "a"])
        compare(ids("git unrelated"), [])
        compare(ids("git git"), ["b", "a"])
    }

    function test_emptyAndOrder() {
        compare(ids(""), ["b", "a", "c", "d", "e"])
        compare(ids(" \t\n "), ["b", "a", "c", "d", "e"])
        compare(ids("", true), ["b", "c", "a", "d", "e"])
        compare(store.snippets.map(function(item) { return item.id }), ["a", "b", "c", "d", "e"])
    }

    function test_unicodeAndLiteralText() {
        compare(ids("čAŠa"), ["d", "e"])
        compare(ids("C\u030cAS\u030cA"), ["d", "e"])
        // Accents are ignored in both directions.
        compare(ids("casa"), ["d", "e"])
        compare(ids("CASA"), ["d", "e"])
        compare(ids("čaša"), ["d", "e"])
        compare(ids("日本語 <b> $1"), ["d"])
        compare(ids(".*"), [])
    }

    function test_accentsIgnored() {
        store.loadFromConfig(JSON.stringify([
            { id: "sr", title: "Đorđe Perović", text: "Beograd" },
            { id: "fr", title: "Crème brûlée", text: "dessert" },
            { id: "pl", title: "Łódź", text: "miasto", category: "Polska", tags: ["żółw"] },
            { id: "ja", title: "が", text: "kana" },
            { id: "el", title: "ΟΔΟΣ", text: "δρόμος" },
            { id: "plain", title: "Perovic", text: "creme" }
        ]))
        compare(ids("djordje"), [])
        compare(ids("dorde perovic"), ["sr"])
        compare(ids("perović"), ["sr", "plain"])
        compare(ids("creme brulee"), ["fr"])
        compare(ids("crème"), ["fr", "plain"])
        compare(ids("lodz"), ["pl"])
        compare(ids("zolw"), ["pl"])
        compare(ids("polska"), ["pl"])
        // Capital and final sigma both match σ and ς.
        compare(ids("οδος"), ["el"])
        compare(ids("ΟΔΟΣ"), ["el"])
        compare(ids("δρομοσ"), ["el"])
        compare(ids("ΔΡΌΜΟΣ"), ["el"])
        // Japanese voicing marks are not accents.
        compare(ids("か"), [])
        compare(ids("が"), ["ja"])
    }

    function test_foldCacheFollowsEdits() {
        compare(ids("casa"), ["d", "e"])
        store.loadFromConfig(JSON.stringify([
            { id: "d", title: "Kuća", text: "dom", tags: ["Šuma"] },
            { id: "e", title: "C\u030cAS\u030cA", text: "decomposed Unicode" }
        ]))
        compare(ids("casa"), ["e"])
        compare(ids("kuca"), ["d"])
        compare(ids("suma"), ["d"])
        store.loadFromConfig(JSON.stringify([
            { id: "d", title: "Kuća", text: "dom", tags: ["Polje"] }
        ]))
        compare(ids("suma"), [])
        compare(ids("polje"), ["d"])
        compare(ids("casa"), [])
    }

    function test_symbolMarksKept() {
        store.loadFromConfig(JSON.stringify([
            { id: "eq", title: "a = b", text: "x ∈ S, x ≤ y, 1" },
            { id: "ne", title: "a ≠ b", text: "x ∉ S, x ≰ y, 1\u20e3" },
            { id: "rec", title: "Recurring", text: "1/3 is 0.3\u0305" },
            { id: "dec", title: "Decimal", text: "0.3 exactly" }
        ]))
        compare(ids("0.3\u0305"), ["rec"])
        compare(ids("0.3"), ["rec", "dec"])
        compare(ids("0.3\u0305 1/3"), ["rec"])
        compare(ids("≠"), ["ne"])
        compare(ids("="), ["eq"])
        compare(ids("∉"), ["ne"])
        compare(ids("∈"), ["eq"])
        compare(ids("≰"), ["ne"])
        compare(ids("≤"), ["eq"])
        compare(ids("1\u20e3"), ["ne"])
        compare(store.getFilteredSnippets(0, "≠", true).map(function(item) { return item.id }), ["ne"])
    }

    function test_selectiveSortMatchesFullSort() {
        store.loadFromConfig(JSON.stringify([
            {id:"a", title:"Zulu", text:"match", usageCount:5, createdAt:100, lastUsedAt:200},
            {id:"b", title:"Alpha", text:"excluded", favorite:true},
            {id:"c", title:"Beta", text:"match", usageCount:5, favorite:true, createdAt:100},
            {id:"d", title:"alpha", text:"match", createdAt:200, lastUsedAt:100},
            {id:"e", title:"ALPHA", text:"match", lastUsedAt:100},
            {id:"f", title:"Beta", text:"excluded"},
            {id:"g", title:"Gamma", text:"match", favorite:true}
        ]))
        for (var mode = 0; mode <= 4; mode++) {
            const full = store.getSortedSnippets(mode)
            const expected = full.filter(function(record) { return record.text === "match" })
                .map(function(record) { return record.id })
            compare(ids("match", mode), expected)
            compare(ids("absent", mode), [])
            compare(ids("", mode), full.map(function(record) { return record.id }))
        }
        compare(store.snippets.map(function(record) { return record.id }), ["a","b","c","d","e","f","g"])
    }

    function test_noMutation() {
        const before = store.configValue
        ids("merge", true)
        ids("review")
        compare(store.configValue, before)
    }

    function fuzzyIds(query, mode = 0) {
        return store.getFilteredSnippets(mode, query, true).map(function(item) { return item.id })
    }

    function test_editDistance() {
        verify(SnippetSearch.withinOneEdit("review", "review"))
        verify(SnippetSearch.withinOneEdit("reveiw", "review"))
        verify(SnippetSearch.withinOneEdit("reviw", "review"))
        verify(SnippetSearch.withinOneEdit("reviews", "review"))
        verify(SnippetSearch.withinOneEdit("rexiew", "review"))
        verify(!SnippetSearch.withinOneEdit("rveiwe", "review"))
        verify(!SnippetSearch.withinOneEdit("revi", "review"))
    }

    function test_fuzzyIsOptional() {
        compare(ids("reveiw"), [])
        compare(fuzzyIds("reveiw"), ["a", "c"])
        compare(fuzzyIds("statsu"), ["b"])
        compare(fuzzyIds("repositroy"), ["b"])
        // Typing the start of a word with a typo.
        compare(fuzzyIds("chekc"), ["b", "c"])
    }

    function test_fuzzyRanksExactFirst() {
        store.loadFromConfig(JSON.stringify([
            { id: "near", title: "Deploy", text: "body", favorite: true },
            { id: "exact", title: "Deplyo notes", text: "body" }
        ]))
        compare(fuzzyIds("deplyo"), ["exact", "near"])
        compare(ids("deplyo"), ["exact"])
    }

    function test_fuzzyNeedsEveryWordAndFourLetters() {
        compare(fuzzyIds("gti"), [])
        compare(fuzzyIds("git reveiw"), ["a"])
        compare(fuzzyIds("reveiw unrelated"), [])
        compare(fuzzyIds("čaša"), ["d", "e"])
        compare(fuzzyIds("čaše"), ["d", "e"])
        compare(fuzzyIds(".*"), [])
        compare(fuzzyIds("merge,before"), [])
        compare(fuzzyIds("mergr"), ["a"])
        compare(fuzzyIds("日本話"), [])
    }

    // Letters and joiners in the punctuation blocks belong to their word.
    function test_fuzzyKeepsWordsWhole() {
        store.loadFromConfig(JSON.stringify([
            { id: "jp", title: "佐々木健一", text: "body" },
            { id: "zero", title: "二〇二六年", text: "body" },
            { id: "fa", title: "می\u200cخواهم", text: "body" },
            { id: "unit", title: "10 µmol/l", text: "body" },
            { id: "quoted", title: "「東京都庁」、“review”…", text: "body" }
        ]))
        compare(fuzzyIds("佐々木健二"), ["jp"])
        compare(fuzzyIds("二〇二七年"), ["zero"])
        compare(fuzzyIds("می\u200cخواهن"), ["fa"])
        compare(fuzzyIds("µmool"), ["unit"])
        // Punctuation still separates words.
        compare(fuzzyIds("東京都廳"), ["quoted"])
        compare(fuzzyIds("reveiw"), ["quoted"])
    }

    function test_fuzzyPrefixInsertionAndDeletion() {
        store.loadFromConfig(JSON.stringify([
            { id: "r", title: "Reviewing", text: "body" },
            { id: "k", title: "野家東京", text: "body" }
        ]))
        compare(fuzzyIds("rview"), ["r"])
        compare(fuzzyIds("revieew"), ["r"])
        compare(fuzzyIds("reveiwi"), ["r"])
        compare(fuzzyIds("rvw"), [])
        // A supplementary character is one character, not two.
        verify(SnippetSearch.withinOneEdit("𠮷野家東京", "野家東京"))
        verify(SnippetSearch.withinOneEdit("野家東京", "野𠮷東京"))
        compare(fuzzyIds("𠮷野家東京"), ["k"])
    }
}
