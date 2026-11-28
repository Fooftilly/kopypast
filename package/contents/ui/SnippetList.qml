/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick

// The popup's snippet list and its keyboard selection. Activating a row
// emits the record itself.
ListView {
    id: list

    // The visible records, in display order.
    property var records: []

    property bool keyboardNavigation: false
    // False while a dialog or menu owns the popup.
    property bool canActivate: true
    signal activated(var snippet)

    clip: true
    keyNavigationEnabled: keyboardNavigation
    model: records
    currentIndex: -1

    function resetSelection() {
        currentIndex = count > 0 ? 0 : -1
    }

    function selectRelative(direction) {
        if (count === 0) {
            currentIndex = -1
            return
        }
        currentIndex = currentIndex < 0 ? 0 : Math.max(0, Math.min(count - 1, currentIndex + direction))
        positionViewAtIndex(currentIndex, ListView.Contain)
    }

    function handleSelection() {
        if (canActivate && keyboardNavigation && currentIndex >= 0 && currentIndex < count)
            activated(records[currentIndex])
    }

    // Leave the list at its start, as when the popup was first opened.
    function clearSelection() {
        currentIndex = -1
        positionViewAtBeginning()
    }

    onCountChanged: resetSelection()
    onModelChanged: resetSelection()
    Component.onCompleted: resetSelection()
    Keys.enabled: keyboardNavigation
    Keys.onEnterPressed: handleSelection()
    Keys.onReturnPressed: handleSelection()
}
