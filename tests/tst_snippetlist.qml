/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

// Keyboard selection of the popup list, with a plain delegate.
Item {
    width: 200
    height: 120

    Local.SnippetList {
        id: list
        anchors.fill: parent
        keyboardNavigation: true
        focus: true
        delegate: Rectangle {
            width: ListView.view.width
            height: 30
        }
    }

    SignalSpy { id: activatedSpy; target: list; signalName: "activated" }

    TestCase {
        name: "SnippetList"
        when: windowShown

        readonly property var records: [
            { id: "a", title: "A" }, { id: "b", title: "B" }, { id: "c", title: "C" },
            { id: "d", title: "D" }, { id: "e", title: "E" }, { id: "f", title: "F" }
        ]

        function init() {
            list.keyboardNavigation = true
            list.canActivate = true
            list.records = records
            list.forceActiveFocus()
            activatedSpy.clear()
        }

        function test_selectionFollowsModel() {
            compare(list.currentIndex, 0)
            list.selectRelative(1)
            compare(list.currentIndex, 1)
            list.records = records.slice(0, 2)
            compare(list.currentIndex, 0)
            list.records = []
            compare(list.currentIndex, -1)
            list.selectRelative(1)
            compare(list.currentIndex, -1)
        }

        function test_selectRelativeClampsAndScrolls() {
            list.selectRelative(-1)
            compare(list.currentIndex, 0)
            for (let i = 0; i < 10; i++)
                list.selectRelative(1)
            compare(list.currentIndex, records.length - 1)
            // The selected row is scrolled into view.
            verify(list.contentY > 0)
            list.clearSelection()
            compare(list.currentIndex, -1)
            compare(list.contentY, 0)
            list.selectRelative(1)
            compare(list.currentIndex, 0)
        }

        function test_activationEmitsTheRecord() {
            list.selectRelative(1)
            keyClick(Qt.Key_Return)
            compare(activatedSpy.count, 1)
            compare(activatedSpy.signalArguments[0][0].id, "b")
            keyClick(Qt.Key_Enter)
            compare(activatedSpy.count, 2)
        }

        function test_activationBlocked() {
            list.canActivate = false
            list.handleSelection()
            list.canActivate = true
            list.keyboardNavigation = false
            list.handleSelection()
            keyClick(Qt.Key_Return)
            compare(activatedSpy.count, 0)
        }
    }
}
