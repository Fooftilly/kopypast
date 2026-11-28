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

    function highlight(value, query) {
        var words = SearchFold.fold(query.trim()).split(/\s+/).filter(function(word) {
            return word !== ""
        })
        if (words.length === 0)
            return { text: value, highlighted: false }

        // Match in folded text, so case, equivalent Unicode spellings and
        // accents are ignored as in search, then mark the original characters.
        var display = value.normalize("NFC")
        var folded = SearchFold.foldWithSource(display)
        var marked = []
        words.forEach(function(word) {
            for (var at = folded.text.indexOf(word); at !== -1;
                    at = folded.text.indexOf(word, at + word.length)) {
                for (var i = folded.starts[at]; i < folded.ends[at + word.length - 1]; i++)
                    marked[i] = true
            }
        })

        var parts = []
        var bold = false
        var any = false
        var run = ""
        for (var j = 0; j <= display.length; j++) {
            var current = j < display.length && marked[j] === true
            if (j === display.length || current !== bold) {
                if (run)
                    parts.push(bold ? "<b>" + escapeText(run) + "</b>" : escapeText(run))
                run = ""
                bold = current
                any = any || current
            }
            if (j < display.length)
                run += display[j]
        }
        if (!any)
            return { text: value, highlighted: false }
        // Only generated bold tags may reach the styled-text renderer.
        return { text: parts.join(""), highlighted: true }
    }
}
