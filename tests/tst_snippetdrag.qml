/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

Item {
    id: scene
    width: 400
    height: 200

    property var nextText: "Hello"
    property int dropAction: Qt.CopyAction
    property string receivedText: ""
    property int clicks: 0

    // Stands in for the popup row: the drag source overlays a clickable item.
    MouseArea {
        id: row
        width: 200
        height: 40
        onClicked: scene.clicks++

        Local.SnippetDragSource {
            id: source
            dragType: Drag.Internal
            snippetId: "a"
            resolveText: function() { return scene.nextText }
        }
    }

    DropArea {
        id: target
        x: 250
        width: 150
        height: 200
        onDropped: function(drop) {
            scene.receivedText = source.draggedText
            drop.accept(scene.dropAction)
        }
    }

    SignalSpy { id: droppedSpy; target: source; signalName: "dropped" }
    SignalSpy { id: draggingSpy; target: source; signalName: "draggingChanged" }

    TestCase {
        name: "SnippetDragSource"
        when: windowShown

        function init() {
            scene.nextText = "Hello"
            scene.dropAction = Qt.CopyAction
            scene.receivedText = ""
            scene.clicks = 0
            target.x = 250
            droppedSpy.clear()
            draggingSpy.clear()
        }

        function test_offersResolvedTextAsPlainText() {
            verify(source.begin())
            verify(source.dragging)
            compare(source.Drag.mimeData["text/plain"], "Hello")
            compare(source.Drag.supportedActions, Qt.CopyAction)
            source.Drag.cancel()
            source.finish(Qt.IgnoreAction)
            compare(droppedSpy.count, 0)
            compare(source.draggedText, "")
        }

        function test_refusesSnippetWithoutDroppableText() {
            scene.nextText = null
            verify(!source.begin())
            verify(!source.dragging)
        }

        function test_dropOnTargetReportsUse() {
            target.x = 0
            verify(source.begin())
            source.finish(source.Drag.drop())
            compare(scene.receivedText, "Hello")
            compare(droppedSpy.count, 1)
            compare(droppedSpy.signalArguments[0][0], "a")
            verify(!source.dragging)
        }

        function test_rejectedDropIsNotAUse() {
            target.x = 0
            scene.dropAction = Qt.IgnoreAction
            verify(source.begin())
            source.finish(source.Drag.drop())
            compare(droppedSpy.count, 0)
            verify(!source.dragging)
        }

        function test_mouseDragStartsAndEndsDrag() {
            mouseDrag(row, 20, 20, 100, 120)
            // Started once and ended once; dropping outside a target is not a use.
            compare(draggingSpy.count, 2)
            verify(!source.dragging)
            compare(droppedSpy.count, 0)
            compare(scene.clicks, 0)
        }

        function test_clickStillReachesRow() {
            mouseClick(row, 20, 20)
            compare(draggingSpy.count, 0)
            compare(scene.clicks, 1)
        }
    }
}
