/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

Item {
    width: 400
    height: 300

    Local.ExactTextArea {
        id: area
        anchors.fill: parent
    }

    TestCase {
        name: "ExactTextArea"
        when: windowShown

        function test_unchanged_data() {
            return [
                {tag:"empty", value:""},
                {tag:"plain", value:" one\n\ttwo 😀\n"},
                {tag:"no-break space", value:"10\u00a0000\u00a0€"},
                {tag:"CRLF", value:"one\r\n\r\ntwo\r\n"},
                {tag:"CR", value:"one\rtwo"},
                {tag:"separators", value:"one\u2028two\u2029three"},
                {tag:"mixed", value:"\u00a0😀\r\n\n\r\u00a0"}
            ]
        }

        function test_unchanged(data) {
            area.setExactText(data.value)
            compare(area.exactText(), data.value)
            // The editor shows what is remembered.
            if (area.originals !== null)
                compare(area.text, area.shownText)
        }

        function test_edits() {
            area.setExactText("a\u00a0b\u00a0c\u00a0d")
            area.insert(0, "x ")
            area.insert(area.length, " y")
            compare(area.exactText(), "x a\u00a0b\u00a0c\u00a0d y")
            // Removes "b" and the space after it.
            area.remove(4, 6)
            compare(area.exactText(), "x a\u00a0c\u00a0d y")
            area.clear()
            compare(area.exactText(), "")
            area.insert(0, "new text")
            compare(area.exactText(), "new text")
        }

        function test_editsBesideANoBreakSpace_data() {
            return [
                {tag:"space before", value:"a\u00a0b", at:1, key:Qt.Key_Space, result:"a \u00a0b"},
                {tag:"space after", value:"a\u00a0b", at:2, key:Qt.Key_Space, result:"a\u00a0 b"},
                {tag:"backspace the space", value:"a \u00a0b", at:2, key:Qt.Key_Backspace, result:"a\u00a0b"},
                {tag:"backspace the no-break space", value:"a \u00a0b", at:3, key:Qt.Key_Backspace, result:"a b"},
                {tag:"delete the space", value:"a \u00a0b", at:1, key:Qt.Key_Delete, result:"a\u00a0b"},
                {tag:"delete the no-break space", value:"a \u00a0b", at:2, key:Qt.Key_Delete, result:"a b"}
            ]
        }

        function test_editsBesideANoBreakSpace(data) {
            area.setExactText(data.value)
            area.forceActiveFocus()
            area.cursorPosition = data.at
            keyClick(data.key)
            compare(area.exactText(), data.result)
        }

        function test_newLines_data() {
            return [
                {tag:"CRLF", value:"a\r\nb", result:"a\r\nb\r\nc"},
                {tag:"mixed", value:"a\r\nb\nb", result:"a\r\nb\nb\nc"},
                {tag:"LF", value:"a\u00a0a\nb", result:"a\u00a0a\nb\nc"}
            ]
        }

        function test_newLines(data) {
            area.setExactText(data.value)
            area.insert(area.length, "\nc")
            compare(area.exactText(), data.result)
        }

        function test_nextTextDiffersOnlyInItsSpace() {
            area.setExactText("10\u00a0km")
            area.setExactText("10 km")
            compare(area.exactText(), "10 km")
            area.setExactText("10\u00a0km")
            compare(area.exactText(), "10\u00a0km")
        }
    }
}
