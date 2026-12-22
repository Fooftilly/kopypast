/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtQuick.Controls

// A plain text editor that keeps the characters it cannot give back. Reading
// text gives a space for a no-break space and \n for every line ending, so
// this remembers the original characters and applies each edit to them. What
// the user types or pastes can only be read as such a space or \n.
TextArea {
    id: area
    textFormat: TextEdit.PlainText

    // The original text as an array with one entry for each character of
    // shownText, or null while text itself is exact.
    property var originals: null
    property string shownText: ""
    property string lineEnding: "\n"

    onTextChanged: track()

    function setExactText(value) {
        if (/[\u00a0\r\u2028\u2029]/.test(value)) {
            originals = value.match(/\r\n|[\s\S]/g)
            shownText = value.replace(/\r\n|[\r\u2028\u2029]/g, "\n").replace(/\u00a0/g, " ")
            // New lines in a text that only has \r\n get the same.
            lineEnding = /\r\n/.test(value) && !/[\r\n]/.test(value.replace(/\r\n/g, "")) ? "\r\n" : "\n"
        } else {
            originals = null
        }
        text = value
    }

    function exactText() {
        track()
        return originals === null ? text : originals.join("")
    }

    // Replaces the changed part. The rest keeps its original characters.
    // Comparing the texts alone cannot tell on which side of an equal
    // character an edit was, such as a space typed beside a no-break space.
    // The cursor is at the end of an edit, so the text after it is the same.
    function track() {
        const current = text
        if (originals === null || current === shownText)
            return
        const shorter = Math.min(current.length, shownText.length)
        const afterCursor = current.length - cursorPosition
        let end = afterCursor <= shorter
            && current.slice(cursorPosition) === shownText.slice(shownText.length - afterCursor) ? afterCursor : 0
        let start = 0
        while (start < shorter - end && current[start] === shownText[start])
            start++
        while (end < shorter - start
                && current[current.length - 1 - end] === shownText[shownText.length - 1 - end])
            end++
        const inserted = current.slice(start, current.length - end).split("")
            .map(function(character) { return character === "\n" ? lineEnding : character })
        originals = originals.slice(0, start).concat(inserted, originals.slice(originals.length - end))
        shownText = current
    }
}
