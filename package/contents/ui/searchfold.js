/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
.pragma library

// Search ignores case, equivalent Unicode spellings and accents: "casa"
// finds "Čaša". Only accents on letters are removed. Marks that change the
// meaning of a symbol stay, so "≠" (= with a solidus overlay), "∉" and a
// keycap still differ from "=", "∈" and the bare digit. Marks of other
// scripts outside the diacritical blocks, such as Japanese voicing marks,
// also stay. Letters with a built-in stroke do not decompose and are mapped
// explicitly.
var strokes = {
    "đ": "d", "Đ": "d", "ł": "l", "Ł": "l", "ø": "o", "Ø": "o",
    "ħ": "h", "Ħ": "h", "ŧ": "t", "Ŧ": "t", "ı": "i"
}
var strokePattern = /[đĐłŁøØħĦŧŦı]/g

// Any combining mark in the diacritical blocks, used to keep a base
// character together with its marks.
function isMark(point) {
    return (point >= 0x0300 && point <= 0x036f) || (point >= 0x1ab0 && point <= 0x1aff)
        || (point >= 0x1dc0 && point <= 0x1dff) || (point >= 0x20d0 && point <= 0x20ff)
        || (point >= 0xfe20 && point <= 0xfe2f)
}

// Accents that may be dropped from a letter. Excludes the overlays
// U+0334–U+0338, which form negated operators, and the marks for symbols
// U+20D0–U+20FF, such as the enclosing keycap.
function isAccent(point) {
    return (point >= 0x0300 && point <= 0x0333) || (point >= 0x0339 && point <= 0x036f)
        || (point >= 0x1ab0 && point <= 0x1aff) || (point >= 0x1dc0 && point <= 0x1dff)
        || (point >= 0xfe20 && point <= 0xfe2f)
}

// A cased letter. Unicode property escapes are not portable across the Qt
// versions Plasma 6 ships.
function isLetter(character) {
    return character.toLowerCase() !== character.toUpperCase()
}

function fold(text) {
    var decomposed = text.normalize("NFD")
    var result = ""
    var letterBase = false
    for (var i = 0; i < decomposed.length;) {
        var point = decomposed.codePointAt(i)
        var character = String.fromCodePoint(point)
        i += character.length
        if (isMark(point)) {
            if (!(letterBase && isAccent(point)))
                result += character
            continue
        }
        letterBase = isLetter(character)
        result += character
    }
    return result.replace(strokePattern, function(letter) { return strokes[letter] })
        .normalize("NFC").toLowerCase()
}

// Folds text and records, for each UTF-16 unit of the result, the range of
// the original text it came from, so a match in folded text can be mapped
// back to the original. A character is folded together with the combining
// marks that follow it. The input should already be NFC.
function foldWithSource(text) {
    var folded = ""
    var starts = []
    var ends = []
    for (var i = 0; i < text.length;) {
        var end = i + String.fromCodePoint(text.codePointAt(i)).length
        while (end < text.length && isMark(text.codePointAt(end)))
            end += String.fromCodePoint(text.codePointAt(end)).length
        var part = fold(text.slice(i, end))
        for (var j = 0; j < part.length; j++) {
            starts.push(i)
            ends.push(end)
        }
        folded += part
        i = end
    }
    return { text: folded, starts: starts, ends: ends }
}
