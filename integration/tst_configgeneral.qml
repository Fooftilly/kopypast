/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
// qmllint disable missing-property
// This test reaches into objects qmllint cannot type: the settings page comes from a Loader, whose item is typed QObject.
import QtQuick
import QtTest

// The General settings page keeps a global shortcut key that changes in
// System Settings while the page is open.
Item {
    id: fixture
    width: 800
    height: 600

    function i18n(text, arg) {
        return arg === undefined ? text : text.replace("%1", String(arg))
    }
    readonly property QtObject plasmoid: QtObject {
        readonly property int formFactor: 0
        readonly property var containment: null
        readonly property QtObject configuration: QtObject {
            property string recopyShortcut: ""
        }
    }

    Loader {
        id: loader
        anchors.fill: parent
        active: false
    }

    TestCase {
        name: "ConfigGeneral"
        when: windowShown

        function init() {
            fixture.plasmoid.configuration.recopyShortcut = "Meta+Ctrl+V"
            // As Plasma creates the page, with the saved values.
            loader.setSource("../package/contents/ui/configGeneral.qml",
                {cfg_recopyShortcut: fixture.plasmoid.configuration.recopyShortcut})
            loader.active = true
            tryVerify(function() { return loader.status === Loader.Ready })
        }

        function cleanup() {
            loader.active = false
        }

        // Plasma writes every cfg_ value on OK and Apply.
        function save() {
            fixture.plasmoid.configuration.recopyShortcut = loader.item.cfg_recopyShortcut
        }

        function shown() {
            return findChild(loader.item, "recopyShortcut").keySequence.toString()
        }

        function test_templateKeepsNoBreakSpaces() {
            const page = loader.item
            const field = findChild(page, "defaultTemplate")
            page.cfg_defaultTemplate = "10\u00a0km"
            compare(field.exactText(), "10\u00a0km")
            compare(page.cfg_defaultTemplate, "10\u00a0km")
            // Typed by the user.
            field.insert(field.length, " far\naway")
            compare(page.cfg_defaultTemplate, "10\u00a0km far\naway")
            // Another value that differs only in its space.
            page.cfg_defaultTemplate = "10\u00a0km"
            page.cfg_defaultTemplate = "10 km"
            compare(field.exactText(), "10 km")
            compare(page.cfg_defaultTemplate, "10 km")
        }

        function test_outsideKeySurvivesOk() {
            fixture.plasmoid.configuration.recopyShortcut = "Meta+Ctrl+B"
            compare(loader.item.cfg_recopyShortcut, "Meta+Ctrl+B")
            compare(shown(), "Meta+Ctrl+B")
            save()
            compare(fixture.plasmoid.configuration.recopyShortcut, "Meta+Ctrl+B")
        }

        function test_keyChosenOnThePageIsKept() {
            loader.item.cfg_recopyShortcut = "Meta+Ctrl+N"
            fixture.plasmoid.configuration.recopyShortcut = "Meta+Ctrl+B"
            compare(loader.item.cfg_recopyShortcut, "Meta+Ctrl+N")
            save()
            compare(fixture.plasmoid.configuration.recopyShortcut, "Meta+Ctrl+N")
            // Saved, so the page follows again.
            fixture.plasmoid.configuration.recopyShortcut = ""
            compare(loader.item.cfg_recopyShortcut, "")
        }
    }
}
