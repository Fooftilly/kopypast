/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
.pragma library
.import "searchfold.js" as SearchFold

// Query-only search over validated snippet records. SnippetModel owns the
// records and passes them in; this module never stores or changes them.

// Some Qt versions split strings into UTF-16 units in Array.from.
function codePoints(text) {
    var result = []
    for (var i = 0; i < text.length; i++) {
        var point = text.codePointAt(i)
        result.push(String.fromCodePoint(point))
        if (point > 0xffff)
            i++
    }
    return result
}

// Optimal string alignment distance, bounded at one edit: a single
// insertion, deletion, substitution or adjacent transposition. Compares
// code points, so a supplementary character counts as one character.
function withinOneEdit(left, right) {
    var a = Array.isArray(left) ? left : codePoints(left)
    var b = Array.isArray(right) ? right : codePoints(right)
    var lengthDifference = a.length - b.length
    if (lengthDifference > 1 || lengthDifference < -1)
        return false
    var i = 0
    while (i < a.length && i < b.length && a[i] === b[i])
        i++
    function same(x, y) {
        if (a.length - x !== b.length - y)
            return false
        for (; x < a.length; x++, y++) {
            if (a[x] !== b[y])
                return false
        }
        return true
    }
    if (i === a.length && i === b.length)
        return true
    if (lengthDifference > 0)
        return same(i + 1, i)
    if (lengthDifference < 0)
        return same(i, i + 1)
    return same(i + 1, i + 1)
        || (a[i] === b[i + 1] && a[i + 1] === b[i] && same(i + 2, i + 2))
}

// A query word of at least four characters tolerates one typo against a
// whole word, or against the start of a longer word while typing (a
// prefix one character shorter, equal or longer than the query).
function fuzzyWordMatch(word, tokens) {
    var query = codePoints(word)
    if (query.length < 4)
        return false
    return tokens.some(function(token) {
        var characters = codePoints(token)
        if (withinOneEdit(query, characters))
            return true
        for (var length = query.length - 1; length <= query.length + 1; length++) {
            if (length < characters.length && withinOneEdit(query, characters.slice(0, length)))
                return true
        }
        return false
    })
}

// Split on whitespace and ASCII, Latin-1, general and CJK punctuation;
// Unicode property escapes are not portable across the Qt versions Plasma 6
// ships. The ranges skip letters and joiners that belong to words: ª, µ and
// º, the zero-width (non-)joiners U+200C and U+200D, and the CJK marks 々, 〆,
// 〇, 〱 to 〵, 〻 and 〼.
function tokenize(folded) {
    return [folded.title, folded.body, folded.category].concat(folded.tags).join(" ")
        .split(/[\s!-\/:-@\[-`{-~\u00a0-\u00a9\u00ab-\u00b4\u00b6-\u00b9\u00bb-\u00bf\u2000-\u200b\u200e-\u206f\u3000-\u3004\u3008-\u3030\u3036-\u303a\u303d-\u303f]+/)
        .filter(function(token) { return token !== "" })
}

// Folded search fields by record ID, reused while the record's searchable
// fields are unchanged, so typing a query does not fold the whole library
// again. Entries are checked against the source text on every lookup, so
// edits, imports, reloads and library switches never return stale fields.
// A plain object, because Map lookups are slow in the Qt 6 JS engine.
function createCache() {
    return { entries: Object.create(null), size: 0 }
}

// Drop entries of removed records once the cache outgrows the library.
function pruneCache(cache, recordCount) {
    if (cache.size > 2 * recordCount + 16) {
        cache.entries = Object.create(null)
        cache.size = 0
    }
}

function foldedFields(snippet, cache) {
    var tagKey = JSON.stringify(snippet.tags)
    var entry = cache.entries[snippet.id]
    if (!entry || entry.sourceTitle !== snippet.title || entry.sourceText !== snippet.text
            || entry.sourceCategory !== snippet.category || entry.sourceTags !== tagKey) {
        entry = {
            sourceTitle: snippet.title,
            sourceText: snippet.text,
            sourceCategory: snippet.category,
            sourceTags: tagKey,
            title: SearchFold.fold(snippet.title),
            body: SearchFold.fold(snippet.text),
            category: SearchFold.fold(snippet.category),
            tags: snippet.tags.map(function(tag) { return SearchFold.fold(tag) })
        }
        if (!(snippet.id in cache.entries))
            cache.size++
        cache.entries[snippet.id] = entry
    }
    return entry
}

// The folded words of a query; empty when the query has no search text.
function queryWords(query) {
    var search = SearchFold.fold(query.trim())
    return search ? search.split(/\s+/) : []
}

// All words must match, in any order, across title, body and metadata,
// ignoring case, equivalent Unicode spellings and accents. Returns the
// matching records in input order, exact matches separate from
// typo-tolerant ones: { exact: [...], approximate: [...] }.
function filter(records, words, fuzzy, cache) {
    var exact = []
    var approximate = []
    if (!cache)
        cache = createCache()
    pruneCache(cache, records.length)
    records.forEach(function(snippet) {
        var folded = foldedFields(snippet, cache)
        var title = folded.title
        var body = folded.body
        var category = folded.category
        var tags = folded.tags
        var tokens = null
        var approximated = false
        var matched = words.every(function(word) {
            if (title.includes(word) || body.includes(word) || category.includes(word)
                    || tags.some(function(tag) { return tag.includes(word) }))
                return true
            if (!fuzzy)
                return false
            // Tokenize lazily: most records match exactly or not at all.
            if (tokens === null)
                tokens = tokenize(folded)
            approximated = fuzzyWordMatch(word, tokens)
            return approximated
        })
        if (matched)
            (approximated ? approximate : exact).push(snippet)
    })
    return { exact: exact, approximate: approximate }
}
