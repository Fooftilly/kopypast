/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import "searchfold.js" as SearchFold

QtObject {
    function escapeText(value) {
        return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }

    // The popup labels show one elided line, so text far beyond the label
    // width can never be seen. Assume at least one pixel per character; the
    // narrowest glyphs are wider, so the cut always lies past the elision.
    function displayLimit(width) {
        return Math.max(512, Math.ceil(width > 0 ? width : 0))
    }

    // The start of value for display, at most limit UTF-16 units, without
    // splitting a surrogate pair or a character from its combining marks.
    function clip(value, limit) {
        if (!(limit > 0) || value.length <= limit)
            return value
        var end = limit
        while (end > 0) {
            var unit = value.charCodeAt(end)
            if (!(unit >= 0xdc00 && unit <= 0xdfff) && !SearchFold.isMark(value.codePointAt(end)))
                break
            end--
        }
        return value.slice(0, end)
    }

    // Returns { text, highlighted }: plain text, or styled text with the
    // query words in bold. With a limit, only the visible start of the text
    // is processed and returned, followed by an ellipsis when it was cut.
    // Search and copying always use the full text.
    function highlight(value, query, limit) {
        var words = SearchFold.fold(query.trim()).split(/\s+/).filter(function(word) {
            return word !== ""
        })
        var shown = clip(value, limit)
        var suffix = shown.length < value.length ? "\u2026" : ""
        if (words.length === 0)
            return { text: shown + suffix, highlighted: false }

        // Match in folded text, so case, equivalent Unicode spellings and
        // accents are ignored as in search, then mark the original characters.
        var display = clip(value.normalize("NFC"), limit)
        var folded = SearchFold.foldWithSource(display)
        var marked = []
        var any = false
        words.forEach(function(word) {
            for (var at = folded.text.indexOf(word); at !== -1;
                    at = folded.text.indexOf(word, at + word.length)) {
                any = true
                for (var i = folded.starts[at]; i < folded.ends[at + word.length - 1]; i++)
                    marked[i] = true
            }
        })
        if (!any)
            return { text: shown + suffix, highlighted: false }

        var parts = []
        var runStart = 0
        var bold = marked[0] === true
        for (var j = 1; j <= display.length; j++) {
            var current = j < display.length && marked[j] === true
            if (j === display.length || current !== bold) {
                var run = escapeText(display.slice(runStart, j))
                parts.push(bold ? "<b>" + run + "</b>" : run)
                runStart = j
                bold = current
            }
        }
        // Only generated bold tags may reach the styled-text renderer.
        return { text: parts.join("") + suffix, highlighted: true }
    }
}
