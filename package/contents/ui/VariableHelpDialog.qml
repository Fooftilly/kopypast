/*
    SPDX-FileCopyrightText: 2025 Vladimir Kosolapov
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Lists what a snippet's text can contain besides plain text. Up and Down
// scroll the list; Escape closes it and returns to the editor.
FittedDialog {
    id: dialog
    title: i18n("Available Variables")
    modal: true
    focus: true
    standardButtons: Dialog.Close
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    preferredWidth: Kirigami.Units.gridUnit * 24
    preferredHeight: Kirigami.Units.gridUnit * 24

    readonly property var entries: [
        { token: "{DATE}", description: i18n("current date in local format") },
        { token: "{TIME}", description: i18n("current time in local format") },
        { token: "{DATETIME}", description: i18n("current date and time") },
        { token: "{ISO_DATE}", description: i18n("date in YYYY-MM-DD format") },
        { token: "{ISO_TIME}", description: i18n("time in HH:mm:ss format") },
        { token: "{ISO_TIME_DASHED}", description: i18n("time in HH-mm-ss format") },
        { token: "{ISO_DATETIME}", description: i18n("full ISO date and time") },
        { token: "{YEAR}", description: i18n("current year (4 digits)") },
        { token: "{MONTH}", description: i18n("current month (01-12)") },
        { token: "{DAY}", description: i18n("current day (01-31)") },
        { token: "{HOUR}", description: i18n("current hour (00-23)") },
        { token: "{HOUR12}", description: i18n("current hour (01-12)") },
        { token: "{MINUTE}", description: i18n("current minute (00-59)") },
        { token: "{SECOND}", description: i18n("current second (00-59)") },
        { token: "{AMPM}", description: i18n("AM/PM marker") },
        { token: "{{PROJECT}}", description: i18n("a field with a name of your choice; Kopypast asks for its value before copying. Use uppercase letters, digits, underscores and single slashes") },
        { token: "\\{DATE}", description: i18n("a backslash copies a variable as it is written") },
        { token: "\\{{PROJECT}}", description: i18n("a backslash copies a field as it is written") }
    ]

    onOpened: {
        list.currentIndex = 0
        list.forceActiveFocus()
    }

    // A layout as the content item, like the other dialogs; see TemplateFieldsDialog.
    contentItem: ColumnLayout {
        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: list
                objectName: "variableHelpList"
                clip: true
                focus: true
                keyNavigationEnabled: true
                model: dialog.entries

                delegate: ItemDelegate {
                    id: row
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    highlighted: ListView.isCurrentItem && ListView.view.activeFocus
                    Accessible.name: modelData.token + " " + modelData.description
                    onClicked: list.currentIndex = index

                    contentItem: ColumnLayout {
                        spacing: 0

                        Label {
                            Layout.fillWidth: true
                            text: row.modelData.token
                            textFormat: Text.PlainText
                            font.family: "monospace"
                            color: row.highlighted ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                        }

                        Label {
                            Layout.fillWidth: true
                            text: row.modelData.description
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            opacity: 0.7
                            color: row.highlighted ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                        }
                    }
                }
            }
        }
    }
}
