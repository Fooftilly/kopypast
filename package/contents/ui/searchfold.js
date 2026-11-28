/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
.pragma library

// Search ignores case, equivalent Unicode spellings and accents: "casa"
// finds "Čaša". Accents are removed from letters, but marks that change the
// meaning of a digit or symbol stay, so "≠" (= with a solidus overlay), "∉",
// "0.3̅" and a keycap still differ from "=", "∈", "0.3" and the bare digit. Marks of other
// scripts outside the diacritical blocks, such as Japanese voicing marks,
// also stay. Letters with a built-in stroke do not decompose and are mapped
// explicitly, as is Greek final sigma.
var strokes = {
    "đ": "d", "Đ": "d", "ł": "l", "Ł": "l", "ø": "o", "Ø": "o",
    "ħ": "h", "Ħ": "h", "ŧ": "t", "Ŧ": "t", "ı": "i",
    // Lowercasing is not contextual in the Qt JS engine, so capital sigma
    // always becomes σ. Fold final sigma to match.
    "ς": "σ"
}
var strokePattern = /[đĐłŁøØħĦŧŦıς]/g

// Any combining mark in the diacritical blocks, used to keep a base
// character together with its marks.
function isMark(point) {
    return (point >= 0x0300 && point <= 0x036f) || (point >= 0x1ab0 && point <= 0x1aff)
        || (point >= 0x1dc0 && point <= 0x1dff) || (point >= 0x20d0 && point <= 0x20ff)
        || (point >= 0xfe20 && point <= 0xfe2f)
}

var ascii = /^[\x00-\x7f]*$/
// Accents directly after a Latin, Greek or Cyrillic letter, which are
// dropped. Marks on anything else stay, so a digit with an overline (a
// recurring decimal) still differs from the digit. Excludes the overlays
// U+0334–U+0338, which form negated operators, and the marks for symbols
// U+20D0–U+20FF, such as the enclosing keycap. Character ranges stand in
// for Unicode property escapes, which are not portable across the Qt
// versions Plasma 6 ships.
var accents = /([A-Za-z\u00aa\u00b5\u00ba\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u02af\u0370-\u0373\u0376-\u0377\u037b-\u037d\u037f\u0386\u0388-\u03ff\u0400-\u0481\u048a-\u052f\u1d00-\u1dbf\u1e00-\u1fbc\u1fc2-\u1fcc\u1fd0-\u1fdb\u1fe0-\u1fec\u1ff2-\u1ffc\u2c60-\u2c7f\ua640-\ua66d\ua680-\ua69b\ua722-\ua7ff\uab30-\uab6f\uff21-\uff3a\uff41-\uff5a])[\u0300-\u0333\u0339-\u036f\u1ab0-\u1aff\u1dc0-\u1dff\ufe20-\ufe2f]+/g

// Works on whole strings with native normalization and regular expressions,
// because search folds every snippet.
function fold(text) {
    if (ascii.test(text))
        return text.toLowerCase()
    return text.normalize("NFD").replace(accents, "$1")
        .replace(strokePattern, function(letter) { return strokes[letter] })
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
        var unit = text.charCodeAt(i)
        var next = i + 1 < text.length ? text.charCodeAt(i + 1) : 0
        if (unit < 0x80 && !(next >= 0x0300 && next <= 0x036f) && !(next >= 0x20d0 && next <= 0x20ff)
                && !(next >= 0x1ab0 && next <= 0x1aff) && !(next >= 0x1dc0 && next <= 0x1dff)
                && !(next >= 0xfe20 && next <= 0xfe2f)) {
            folded += text[i].toLowerCase()
            starts.push(i)
            ends.push(i + 1)
            i++
            continue
        }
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
