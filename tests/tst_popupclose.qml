/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtTest
import "../package/contents/ui" as Local

TestCase {
    name: "PopupCloseController"
    Local.PopupCloseController { id: controller }
    SignalSpy { id: closed; target: controller; signalName: "closeRequested" }

    function init() {
        controller.expanded = false
        controller.panel = true
        controller.pinned = false
        controller.delay = 80
        controller.closeWhenAway = false
        controller.pointerInside = false
        controller.windowActive = true
        controller.holding = false
        controller.awayDelay = 80
        controller.expanded = true
        closed.clear()
    }

    function leave() {
        controller.pointerInside = false
        controller.windowActive = false
    }

    function test_awayClosesAfterDelay() {
        controller.closeWhenAway = true
        leave()
        verify(controller.awayPending)
        compare(closed.count, 0)
        tryCompare(closed, "count", 1)
    }

    function test_awayNeedsSettingOff() {
        leave()
        verify(!controller.awayPending)
        wait(160)
        compare(closed.count, 0)
    }

    function test_awayStaysOpenWhileActiveOrHovered() {
        controller.closeWhenAway = true
        // Opened with the shortcut while the pointer is elsewhere: still active.
        controller.pointerInside = false
        verify(!controller.awayPending)
        // Focus followed the pointer away and back into the popup.
        controller.windowActive = false
        controller.pointerInside = true
        verify(!controller.awayPending)
        wait(160)
        compare(closed.count, 0)
    }

    function test_returningCancelsAway() {
        controller.closeWhenAway = true
        leave()
        verify(controller.awayPending)
        controller.pointerInside = true
        verify(!controller.awayPending)
        wait(160)
        compare(closed.count, 0)
    }

    function test_holdingAndPinnedKeepOpen() {
        controller.closeWhenAway = true
        controller.holding = true
        leave()
        verify(!controller.awayPending)
        controller.holding = false
        verify(controller.awayPending)
        controller.pinned = true
        verify(!controller.awayPending)
        controller.panel = false
        controller.pinned = false
        verify(!controller.awayPending)
        wait(160)
        compare(closed.count, 0)
    }

    function test_delayedClose() {
        controller.requestClose()
        verify(controller.pending)
        tryCompare(closed, "count", 1)
        verify(!controller.pending)
    }

    function test_reopenCancels() {
        controller.requestClose()
        controller.expanded = false
        controller.expanded = true
        verify(!controller.pending)
        wait(160)
        compare(closed.count, 0)
    }

    function test_pinCancels() {
        controller.requestClose()
        controller.pinned = true
        controller.pinned = false
        verify(!controller.pending)
        wait(160)
        compare(closed.count, 0)
    }

    function test_immediateAndNonPanel() {
        controller.delay = 0
        controller.requestClose()
        compare(closed.count, 1)
        controller.panel = false
        controller.requestClose()
        compare(closed.count, 1)
        controller.panel = true
        controller.pinned = true
        controller.requestClose()
        compare(closed.count, 1)
    }
}
