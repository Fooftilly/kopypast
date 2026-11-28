// SPDX-License-Identifier: GPL-3.0-or-later
// A separate client that receives a system drag from the popup.
// Usage: qml Receiver.qml -- accept|refuse
// On X11, where no window manager runs, it sits right of the popup. Under
// Weston the compositor places it and popup-drag.sh reads its position.
// With "maximized", KWin sizes it for panel-session.sh.
import QtQuick
import QtQuick.Window

Window {
    id: window
    readonly property bool accepting: Qt.application.arguments.indexOf("accept") >= 0
    // panel-session.sh lets the window manager size it to the free screen.
    readonly property bool maximized: Qt.application.arguments.indexOf("maximized") >= 0
    // The snippet seeded by popup-drag.sh, with {YEAR} resolved when the
    // drag starts.
    readonly property string expected: "    Kopypast drag and drop " + new Date().getFullYear()
        + "\n<b>literal</b>\tčćž 日本語 😀\n"
    property bool reported: false

    title: "Kopypast drop receiver"
    color: "white"
    x: 1280
    y: 100
    width: 400
    height: 300
    visibility: maximized ? Window.Maximized : Window.Windowed
    // panel-session.sh checks that clicking here moves focus away from the
    // popup.
    onActiveChanged: console.warn("KOPYPAST_RECEIVER_ACTIVE " + active)

    Timer {
        running: !window.reported
        repeat: true
        interval: 200
        onTriggered: {
            if (window.width > 0) {
                console.warn("KOPYPAST_RECEIVER_READY")
                window.reported = true
            }
        }
    }

    DropArea {
        anchors.fill: parent
        onEntered: function(drag) {
            console.warn("KOPYPAST_DROP_ENTERED " + JSON.stringify(drag.formats))
            if (window.accepting) {
                drag.accept(Qt.CopyAction)
            } else {
                drag.accepted = false
                console.warn("KOPYPAST_DROP_REFUSED")
            }
        }
        onDropped: function(drop) {
            const text = drop.getDataAsString("text/plain")
            console.warn("KOPYPAST_DROP_RECEIVED " + JSON.stringify(text))
            if (!window.accepting) {
                drop.accepted = false
                return
            }
            drop.accept(Qt.CopyAction)
            console.warn(text === window.expected ? "KOPYPAST_DROP_TEXT_OK" : "KOPYPAST_DROP_TEXT_MISMATCH")
        }
    }
}
