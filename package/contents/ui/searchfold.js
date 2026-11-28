/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
.pragma library

// Search ignores case, equivalent Unicode spellings and accents: "casa"
// finds "Čaša". Only the combining diacritical mark blocks are removed, so
// marks that are part of other scripts, such as Japanese voicing marks,
// still count. Letters with a built-in stroke do not decompose and are
// mapped explicitly.
var marks = /[̀-ͯ᪰-᫿᷀-᷿⃐-⃿︠-︯]/g
var strokes = {
    "đ": "d", "Đ": "d", "ł": "l", "Ł": "l", "ø": "o", "Ø": "o",
    "ħ": "h", "Ħ": "h", "ŧ": "t", "Ŧ": "t", "ı": "i"
}
var strokePattern = /[đĐłŁøØħĦŧŦı]/g

function fold(text) {
    return text.normalize("NFD").replace(marks, "")
        .replace(strokePattern, function(letter) { return strokes[letter] })
        .normalize("NFC").toLowerCase()
}

// Folds text and records, for each UTF-16 unit of the result, the range of
// the original text it came from, so a match in folded text can be mapped
// back to the original. The input should already be NFC.
function foldWithSource(text) {
    var folded = ""
    var starts = []
    var ends = []
    for (var i = 0; i < text.length;) {
        var point = text.codePointAt(i)
        var width = point > 0xffff ? 2 : 1
        var part = fold(text.slice(i, i + width))
        for (var j = 0; j < part.length; j++) {
            starts.push(i)
            ends.push(i + width)
        }
        folded += part
        i += width
    }
    return { text: folded, starts: starts, ends: ends }
}
