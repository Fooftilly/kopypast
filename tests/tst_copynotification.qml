/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

// The notification after the global shortcut copied a snippet.
Item {
    id: fixture

    // Plasma provides i18n() to the widget.
    function i18n(text, arg) { return text.replace("%1", function() { return arg }) }

    QtObject {
        id: fake
        property string title: ""
        property var sent: []
        function sendEvent() { sent = sent.concat([title]) }
    }

    Local.CopyNotification {
        id: notice
        notification: fake
    }

    TestCase {
        name: "CopyNotification"

        function init() {
            fake.sent = []
        }

        function test_namesTheSnippet() {
            verify(notice.show("Signature"))
            verify(notice.show("<b>$&</b> %1"))
            compare(fake.sent, ["Copied “Signature”", "Copied “<b>$&</b> %1”"])
        }

        function test_longTitleIsShortened() {
            verify(notice.show("a".repeat(60)))
            verify(notice.show("a".repeat(61)))
            verify(notice.show("a" + "😀".repeat(40)))
            compare(fake.sent, ["Copied “" + "a".repeat(60) + "”",
                                "Copied “" + "a".repeat(60) + "…”",
                                "Copied “a" + "😀".repeat(29) + "…”"])
        }
    }
}
