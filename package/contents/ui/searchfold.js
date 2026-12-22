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

// Combining marks of every other script in the Basic Multilingual Plane, such
// as Thai and Indic vowel signs and viramas (Unicode categories Mn, Mc and Me,
// plus the Thai and Lao AM signs), and the variation selectors.
var scriptMarks = new RegExp("["
    + "\u0483-\u0489\u0591-\u05bd\u05bf\u05c1-\u05c2\u05c4-\u05c5\u05c7\u0610-\u061a"
    + "\u064b-\u065f\u0670\u06d6-\u06dc\u06df-\u06e4\u06e7-\u06e8\u06ea-\u06ed\u0711"
    + "\u0730-\u074a\u07a6-\u07b0\u07eb-\u07f3\u07fd\u0816-\u0819\u081b-\u0823\u0825-\u0827"
    + "\u0829-\u082d\u0859-\u085b\u0898-\u089f\u08ca-\u08e1\u08e3-\u0903\u093a-\u093c"
    + "\u093e-\u094f\u0951-\u0957\u0962-\u0963\u0981-\u0983\u09bc\u09be-\u09cd\u09d7"
    + "\u09e2-\u09e3\u09fe-\u0a03\u0a3c-\u0a51\u0a70-\u0a71\u0a75\u0a81-\u0a83\u0abc"
    + "\u0abe-\u0acd\u0ae2-\u0ae3\u0afa-\u0b03\u0b3c\u0b3e-\u0b57\u0b62-\u0b63\u0b82"
    + "\u0bbe-\u0bcd\u0bd7\u0c00-\u0c04\u0c3c\u0c3e-\u0c56\u0c62-\u0c63\u0c81-\u0c83\u0cbc"
    + "\u0cbe-\u0cd6\u0ce2-\u0ce3\u0cf3-\u0d03\u0d3b-\u0d3c\u0d3e-\u0d4d\u0d57\u0d62-\u0d63"
    + "\u0d81-\u0d83\u0dca-\u0ddf\u0df2-\u0df3\u0e31\u0e33-\u0e3a\u0e47-\u0e4e\u0eb1"
    + "\u0eb3-\u0ebc\u0ec8-\u0ece\u0f18-\u0f19\u0f35\u0f37\u0f39\u0f3e-\u0f3f\u0f71-\u0f84"
    + "\u0f86-\u0f87\u0f8d-\u0fbc\u0fc6\u102b-\u103e\u1056-\u1059\u105e-\u1060\u1062-\u1064"
    + "\u1067-\u106d\u1071-\u1074\u1082-\u108d\u108f\u109a-\u109d\u135d-\u135f\u1712-\u1715"
    + "\u1732-\u1734\u1752-\u1753\u1772-\u1773\u17b4-\u17d3\u17dd\u180b-\u180d\u180f"
    + "\u1885-\u1886\u18a9\u1920-\u193b\u1a17-\u1a1b\u1a55-\u1a7f\u1ab0-\u1b04\u1b34-\u1b44"
    + "\u1b6b-\u1b73\u1b80-\u1b82\u1ba1-\u1bad\u1be6-\u1bf3\u1c24-\u1c37\u1cd0-\u1cd2"
    + "\u1cd4-\u1ce8\u1ced\u1cf4\u1cf7-\u1cf9\u1dc0-\u1dff\u20d0-\u20f0\u2cef-\u2cf1\u2d7f"
    + "\u2de0-\u2dff\u302a-\u302f\u3099-\u309a\ua66f-\ua672\ua674-\ua67d\ua69e-\ua69f"
    + "\ua6f0-\ua6f1\ua802\ua806\ua80b\ua823-\ua827\ua82c\ua880-\ua881\ua8b4-\ua8c5"
    + "\ua8e0-\ua8f1\ua8ff\ua926-\ua92d\ua947-\ua953\ua980-\ua983\ua9b3-\ua9c0\ua9e5"
    + "\uaa29-\uaa36\uaa43\uaa4c-\uaa4d\uaa7b-\uaa7d\uaab0\uaab2-\uaab4\uaab7-\uaab8"
    + "\uaabe-\uaabf\uaac1\uaaeb-\uaaef\uaaf5-\uaaf6\uabe3-\uabea\uabec-\uabed\ufb1e"
    + "\ufe00-\ufe0f\ufe20-\ufe2f"
    + "]")

// Whether a character continues the user-perceived character before it: marks,
// the zero-width (non-)joiners, emoji skin tones, emoji tags and supplementary
// variation selectors.
function extendsCluster(point) {
    if (point < 0x0300)
        return false
    if (point > 0xffff)
        return (point >= 0x1f3fb && point <= 0x1f3ff) || (point >= 0xe0020 && point <= 0xe01ef)
    return isMark(point) || point === 0x200c || point === 0x200d
        || scriptMarks.test(String.fromCharCode(point))
}

// Whether next belongs to the cluster ending in last although it is no mark:
// an emoji after a zero-width joiner, or the consonant after a virama in the
// Indic scripts that join the two into one conjunct.
function joinsCluster(last, next) {
    if (last === 0x200d)
        return next >= 0x1f000 && next <= 0x1faff || next >= 0x2190 && next <= 0x2bff
    // Devanagari, Bengali, Gujarati, Oriya, Telugu and Malayalam place their
    // virama and consonants at the same offsets in their blocks.
    if (last !== 0x094d && last !== 0x09cd && last !== 0x0acd && last !== 0x0b4d
            && last !== 0x0c4d && last !== 0x0d4d)
        return false
    var offset = next - (last - 0x4d)
    return (offset >= 0x15 && offset <= 0x39) || (offset >= 0x58 && offset <= 0x5f)
}

// The index after the user-perceived character that starts at index.
function clusterEnd(text, index) {
    var last = text.codePointAt(index)
    var end = index + (last > 0xffff ? 2 : 1)
    while (end < text.length) {
        var next = text.codePointAt(end)
        if (!extendsCluster(next) && !joinsCluster(last, next))
            break
        last = next
        end += next > 0xffff ? 2 : 1
    }
    return end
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
// back to the original. A user-perceived character, such as a letter with its
// marks or a joined emoji, is folded as a whole and never split. The input
// should already be NFC.
function foldWithSource(text) {
    var folded = ""
    var starts = []
    var ends = []
    for (var i = 0; i < text.length;) {
        var unit = text.charCodeAt(i)
        var next = i + 1 < text.length ? text.charCodeAt(i + 1) : 0
        // Nothing below U+0300 continues a character.
        if (unit < 0x80 && next < 0x0300) {
            folded += text[i].toLowerCase()
            starts.push(i)
            ends.push(i + 1)
            i++
            continue
        }
        var end = clusterEnd(text, i)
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
