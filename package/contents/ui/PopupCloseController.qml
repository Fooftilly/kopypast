/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick

Item {
    id: controller
    visible: false

    property bool expanded: false
    property bool pinned: false
    property bool panel: false
    property int delay: 0
    readonly property bool pending: timer.running
    signal closeRequested()

    // With closing on focus loss turned off, a click into another window
    // cannot be seen: with focus following the mouse, that window is already
    // active before the click, and Wayland never shows a widget clicks meant
    // for other applications. So the popup closes once it has lost focus and
    // the pointer has stayed outside it for awayDelay. A dialog, a menu or a
    // drag holds it open.
    property bool closeWhenAway: false
    property bool pointerInside: false
    property bool windowActive: true
    property bool holding: false
    property int awayDelay: 1500
    readonly property bool away: closeWhenAway && expanded && !pinned && panel
        && !pointerInside && !windowActive && !holding
    readonly property bool awayPending: awayTimer.running

    onAwayChanged: {
        if (away)
            awayTimer.restart()
        else
            awayTimer.stop()
    }

    onExpandedChanged: timer.stop()
    onPinnedChanged: timer.stop()
    onPanelChanged: timer.stop()
    onDelayChanged: timer.stop()

    function cancelPending() {
        timer.stop()
    }

    function requestClose() {
        if (!expanded || pinned || !panel)
            return
        if (delay > 0)
            timer.restart()
        else
            closeRequested()
    }

    Timer {
        id: timer
        interval: controller.delay
        repeat: false
        onTriggered: {
            if (controller.expanded && !controller.pinned && controller.panel)
                controller.closeRequested()
        }
    }

    Timer {
        id: awayTimer
        interval: controller.awayDelay
        repeat: false
        onTriggered: {
            if (controller.away)
                controller.closeRequested()
        }
    }
}
