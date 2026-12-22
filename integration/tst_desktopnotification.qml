/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// qmllint disable missing-property
// This test reaches into an object qmllint cannot type: the notification comes from createQmlObject().
import QtQuick
import QtTest
import "../package/contents/ui" as Local

// Checks CopyNotification.qml against KDE's own notification type, which it
// loads at runtime. A wrong property name would only show as a warning there.
Item {
    // Plasma provides i18n() to the widget.
    function i18n(text, arg) { return text.replace("%1", function() { return arg }) }

    Local.CopyNotification {
        id: notice
    }

    TestCase {
        name: "DesktopNotification"

        function test_kdeNotificationLoads() {
            notice.load()
            verify(notice.notification !== null)
            compare(notice.notification.componentName, "plasma_workspace")
            compare(notice.notification.eventId, "notification")
            compare(notice.notification.hints.transient, true)
            compare(typeof notice.notification.sendEvent, "function")
        }
    }
}
