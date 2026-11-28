/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

// Lets a popup row be dragged into another application as plain text.
// Dropping does not need keyboard focus, so it also works on Wayland, where
// the widget cannot hand focus back to the window the text is meant for.
Item {
    id: source
    visible: false

    property string snippetId: ""
    // Returns the text to drop, or null when the snippet cannot be dropped
    // as is, for example because it asks for template fields first.
    property var resolveText: function() { return null }
    // Tests use Drag.Internal; Automatic starts a system drag.
    property int dragType: Drag.Automatic
    readonly property bool dragging: Drag.active
    property string draggedText: ""

    // Emitted just before the drag starts, and once the target accepted the text.
    signal started(string snippetId)
    signal dropped(string snippetId)

    Drag.dragType: dragType
    Drag.supportedActions: Qt.CopyAction
    Drag.proposedAction: Qt.CopyAction
    Drag.mimeData: ({ "text/plain": draggedText })
    Drag.onDragFinished: function(dropAction) { source.finish(dropAction) }

    function begin() {
        if (Drag.active || snippetId === "")
            return false
        var text = resolveText()
        if (typeof text !== "string")
            return false
        draggedText = text
        started(snippetId)
        // An automatic drag runs to completion inside this assignment.
        Drag.active = true
        return true
    }

    function finish(dropAction) {
        var id = snippetId
        draggedText = ""
        // dragFinished passes a Qt::DropAction, which need not be a plain
        // JavaScript number, so compare by value.
        var action = Number(dropAction)
        // Report the drop once the drag has fully unwound. A handler that
        // records the use rebuilds the list, which destroys this row; doing
        // that while the system drag is still returning froze the widget in
        // the live drag test.
        if (action === Qt.CopyAction || action === Qt.MoveAction)
            Qt.callLater(function() { source.dropped(id) })
    }

    // The handler acts for the row itself, so presses and clicks still
    // reach the row; only a drag past the threshold is taken over.
    DragHandler {
        id: handler
        parent: source.parent
        target: null
        acceptedButtons: Qt.LeftButton
        onActiveChanged: {
            if (active)
                source.begin()
            else if (source.dragType !== Drag.Automatic && source.Drag.active)
                source.finish(source.Drag.drop())
        }
    }
}
