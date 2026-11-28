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
    // width can never be seen. Assume at least one pixel per character that
    // has width; real glyphs are wider, so the cut lies past the elision.
    function displayLimit(width) {
        return Math.max(512, Math.ceil(width > 0 ? width : 0))
    }

    // Characters that may take no horizontal space: combining marks, line
    // breaks and controls, zero-width and bidirectional format characters,
    // fillers, variation selectors and tags. Counting too many of them as
    // zero-width only shows more text; counting one with no width as visible
    // could hide text that fits, so the list errs towards zero-width.
    function zeroWidth(point) {
        return SearchFold.isMark(point)
            || (point < 0x20 && point !== 0x09) || (point >= 0x7f && point <= 0x9f)
            || point === 0xad || point === 0x34f || point === 0x61c
            || (point >= 0x115f && point <= 0x1160) || (point >= 0x17b4 && point <= 0x17b5)
            || (point >= 0x180b && point <= 0x180f) || (point >= 0x200b && point <= 0x200f)
            || (point >= 0x2028 && point <= 0x202e) || (point >= 0x2060 && point <= 0x206f)
            || point === 0x3164 || (point >= 0xfe00 && point <= 0xfe0f) || point === 0xfeff
            || point === 0xffa0 || (point >= 0xfff0 && point <= 0xfff8)
            || (point >= 0x1bca0 && point <= 0x1bca3) || (point >= 0x1d173 && point <= 0x1d17a)
            || (point >= 0xe0000 && point <= 0xe0fff)
    }

    // The start of value holding at most limit characters with width, plus
    // the zero-width characters among them. Never splits a surrogate pair or
    // a character from the marks that follow it.
    function clip(value, limit) {
        if (!(limit > 0) || value.length <= limit)
            return value
        var visible = 0
        var i = 0
        while (i < value.length) {
            var point = value.codePointAt(i)
            if (!zeroWidth(point)) {
                if (visible === limit)
                    break
                visible++
            }
            i += point > 0xffff ? 2 : 1
        }
        return value.slice(0, i)
    }

    // Returns { text, highlighted }: plain text, or styled text with the
    // query words in bold. With a limit, only the visible start of the text
    // is processed and returned, followed by an ellipsis when it was cut.
    // Search and copying always use the full text.
    //
    // Counting characters cannot bound the width of every script: marks
    // missing from zeroWidth(), such as Hebrew points, take no space either.
    // fills(text), when given, says whether text fills the label; a cut
    // that would not fill it is dropped and the whole text is shown.
    function highlight(value, query, limit, fills) {
        var words = SearchFold.fold(query.trim()).split(/\s+/).filter(function(word) {
            return word !== ""
        })
        var shown = clip(value, limit)
        if (shown.length < value.length && typeof fills === "function" && !fills(shown)) {
            limit = undefined
            shown = value
        }
        var suffix = shown.length < value.length ? "\u2026" : ""
        if (words.length === 0)
            return { text: shown + suffix, highlighted: false }

        // Match in folded text, so case, equivalent Unicode spellings and
        // accents are ignored as in search, then mark the original characters.
        var normalized = value.normalize("NFC")
        var display = clip(normalized, limit)
        // The cut is decided on the composed text shown here.
        var displaySuffix = display.length < normalized.length ? "\u2026" : ""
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
        return { text: parts.join("") + displaySuffix, highlighted: true }
    }
}
