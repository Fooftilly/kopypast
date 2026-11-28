/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtQuick.Controls
import QtTest
import "../package/contents/ui" as Local

// The popup row with Kirigami: what it shows and the intents it reports.
Item {
    id: fixture
    width: 420
    height: 120

    function i18n(text) {
        return text
    }

    Local.SearchHighlighter { id: highlighter }

    Local.SnippetRow {
        id: row
        width: fixture.width
        snippet: ({ id: "a", title: "Git <review>", text: "Inspect\nthe pull request", favorite: true, isNew: true })
        highlighter: highlighter
        resolveDragText: function() { return "Inspect" }
    }

    SignalSpy { id: activatedSpy; target: row; signalName: "activated" }
    SignalSpy { id: manageSpy; target: row; signalName: "manageRequested" }

    TestCase {
        name: "SnippetRow"
        when: windowShown

        function child(name) {
            const item = findChild(row, name)
            verify(item !== null, name)
            return item
        }

        function init() {
            row.snippet = { id: "a", title: "Git <review>", text: "Inspect\nthe pull request", favorite: true, isNew: true }
            row.searchQuery = ""
            row.showPreview = true
            row.showNewBadge = false
            row.selected = false
            row.manageEnabled = true
            activatedSpy.clear()
            manageSpy.clear()
        }

        function test_plainTextAndMarks() {
            const title = child("snippetTitle")
            compare(title.text, "Git <review>")
            compare(title.textFormat, Text.PlainText)
            compare(title.Accessible.name, "Git <review>")
            compare(title.elide, Text.ElideRight)
            verify(child("snippetPreview").visible)
            verify(child("favoriteIcon").visible)
            verify(!child("newBadge").visible)
            row.showNewBadge = true
            verify(child("newBadge").visible)
            row.showPreview = false
            verify(!child("snippetPreview").visible)
        }

        function test_searchHighlightIsEscaped() {
            row.searchQuery = "review"
            const title = child("snippetTitle")
            compare(title.textFormat, Text.StyledText)
            verify(title.text.indexOf("&lt;") >= 0)
            verify(title.text.indexOf("<b>review</b>") >= 0)
            // The accessible name stays the original text.
            compare(title.Accessible.name, "Git <review>")
        }

        function test_selectionColors() {
            row.selected = true
            verify(row.highlighted)
            row.selected = false
            verify(!row.highlighted)
        }

        function test_clickAndManage() {
            mouseClick(row, 40, row.height / 2)
            tryCompare(activatedSpy, "count", 1)
            compare(activatedSpy.signalArguments[0][0].id, "a")

            const manage = child("manageButton")
            mouseClick(manage)
            tryCompare(manageSpy, "count", 1)
            compare(manageSpy.signalArguments[0][0], "a")

            row.manageEnabled = false
            verify(!manage.enabled)
            mouseClick(manage)
            compare(manageSpy.count, 1)
        }

        function test_marksWithoutWidthDoNotHideText() {
            // Hebrew points take no space; the measured fallback shows the
            // word after them.
            const body = "a" + "\u05b0".repeat(600) + "review"
            row.snippet = { id: "c", title: "Points", text: body, favorite: false, isNew: false }
            row.searchQuery = "review"
            verify(child("snippetPreview").text.endsWith("<b>review</b>"))
        }

        function test_longTextIsClippedForDisplayOnly() {
            const body = "Inspect the pull request\n".repeat(400)
            row.snippet = { id: "b", title: "Long", text: body, favorite: false, isNew: false }
            row.searchQuery = "inspect"
            const preview = child("snippetPreview")
            verify(preview.text.length < 1200)
            verify(preview.text.indexOf("<b>Inspect</b>") === 0)
            compare(preview.Accessible.name, body)
            row.searchQuery = ""
            verify(preview.text.length < 1200)
            compare(preview.textFormat, Text.PlainText)
            mouseClick(row, 40, row.height / 2)
            tryCompare(activatedSpy, "count", 1)
            // Activation hands over the full record, so copies are complete.
            compare(activatedSpy.signalArguments[0][0].text, body)
        }
    }
}
