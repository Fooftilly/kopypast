/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick

// Tells which snippet the global shortcut copied, since the popup stays
// closed. The notification closes by itself and is not kept in the history.
QtObject {
    id: notice

    readonly property int maximumTitleLength: 60

    // An object with title and sendEvent(), such as KDE's Notification.
    // Owners and tests may supply it; otherwise it is created on first use.
    property var notification: null
    property bool loaded: false

    // Loaded at runtime, so the widget works without the module.
    function load() {
        if (loaded)
            return
        loaded = true
        if (notification !== null)
            return
        try {
            notification = Qt.createQmlObject(
                "import org.kde.notification; Notification {"
                + " componentName: 'plasma_workspace'; eventId: 'notification';"
                + " iconName: 'edit-copy'; urgency: Notification.LowUrgency;"
                + " flags: Notification.CloseOnTimeout; hints: ({'transient': true}) }",
                notice, "OptionalNotification")
        } catch (error) {
            console.warn("Kopypast: notifications are not available")
        }
    }

    // Returns whether a notification was sent.
    function show(snippetTitle) {
        load()
        if (notification === null)
            return false
        var shown = snippetTitle
        if (shown.length > maximumTitleLength) {
            // Does not cut an emoji in half.
            shown = shown.slice(0, maximumTitleLength).replace(/[\uD800-\uDBFF]$/, "") + "…"
        }
        notification.title = i18n("Copied “%1”", shown)
        notification.sendEvent()
        return true
    }
}
