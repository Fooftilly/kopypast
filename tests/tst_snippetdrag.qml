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
    Local.PopupCloseController {
        id: closeController
        panel: true
        expanded: true
        delay: 80
    }
    Connections {
        target: source
        function onStarted() { closeController.cancelPending() }
    }

    SignalSpy { id: closedSpy; target: closeController; signalName: "closeRequested" }
    SignalSpy { id: startedSpy; target: source; signalName: "started" }
    SignalSpy { id: endedSpy; target: source; signalName: "ended" }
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
            startedSpy.clear()
            endedSpy.clear()
            closedSpy.clear()
        }

        function test_offersResolvedTextAsPlainText() {
            verify(source.begin())
            verify(source.dragging)
            compare(source.Drag.mimeData["text/plain"], "Hello")
            compare(source.Drag.supportedActions, Qt.CopyAction)
            source.Drag.cancel()
            source.finish(Qt.IgnoreAction)
            compare(droppedSpy.count, 0)
            compare(endedSpy.count, 1)
            compare(source.draggedText, "")
        }

        function test_refusesSnippetWithoutDroppableText() {
            scene.nextText = null
            verify(!source.begin())
            verify(!source.dragging)
            compare(startedSpy.count, 0)
        }

        function test_dropOnTargetReportsUse() {
            target.x = 0
            verify(source.begin())
            source.finish(source.Drag.drop())
            compare(scene.receivedText, "Hello")
            // Reported after the drag has unwound, not from inside it.
            compare(droppedSpy.count, 0)
            tryCompare(droppedSpy, "count", 1)
            compare(droppedSpy.signalArguments[0][0], "a")
            verify(!source.dragging)
        }

        function test_rejectedDropIsNotAUse() {
            target.x = 0
            scene.dropAction = Qt.IgnoreAction
            verify(source.begin())
            source.finish(source.Drag.drop())
            wait(50)
            compare(droppedSpy.count, 0)
            compare(endedSpy.count, 1)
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

        // A copy schedules a delayed close; a drag started before it fires
        // keeps the popup open, as the popup wires started to cancelPending.
        function test_dragCancelsPendingCopyClose() {
            closeController.requestClose()
            verify(closeController.pending)
            verify(source.begin())
            compare(startedSpy.count, 1)
            verify(!closeController.pending)
            wait(160)
            compare(closedSpy.count, 0)
            source.Drag.cancel()
            source.finish(Qt.IgnoreAction)
        }

        function test_clickStillReachesRow() {
            mouseClick(row, 20, 20)
            compare(draggingSpy.count, 0)
            compare(scene.clicks, 1)
        }
    }
}
