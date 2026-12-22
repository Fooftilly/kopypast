/*
    SPDX-FileCopyrightText: 2025 Vladimir Kosolapov
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kcmutils
import org.kde.kirigami as Kirigami
import org.kde.kquickcontrols as KQuickControls

SimpleKCM {
    id: generalPage

    property alias cfg_useSymbolicIcon: useSymbolicIcon.checked
    property alias cfg_showSearchField: showSearchField.checked
    property alias cfg_showToolbarPanel: showToolbarPanel.checked
    property alias cfg_showOnlyTitles: showOnlyTitles.checked
    property alias cfg_showNewBadges: showNewBadges.checked
    // Not an alias of the text, which gives no-break spaces as spaces.
    property string cfg_defaultTemplate: ""
    onCfg_defaultTemplateChanged: {
        if (defaultTemplate.exactText() !== cfg_defaultTemplate)
            defaultTemplate.setExactText(cfg_defaultTemplate)
    }
    property alias cfg_maxSnippets: maxSnippetsSpinner.value
    property alias cfg_closeAfterCopy: closeAfterCopyCombo.currentIndex
    property alias cfg_closeOnFocusLoss: closeOnFocusLoss.checked
    property int cfg_sortMode: -1
    property alias cfg_useKbdNavigation: useKbdNavigation.checked
    property alias cfg_clearSearchOnCopy: clearSearchOnCopy.checked
    property alias cfg_fuzzySearch: fuzzySearch.checked
    property alias cfg_handleVariables: handleVariables.checked
    property alias cfg_autoBackup: autoBackup.checked
    property string cfg_recopyShortcut: ""

    // The key can change in System Settings while this page is open, and
    // saving the page writes every value back. Follow it unless the user
    // picked another key here.
    property string savedRecopyShortcut: ""
    Component.onCompleted: savedRecopyShortcut = cfg_recopyShortcut
    Connections {
        target: plasmoid.configuration
        function onRecopyShortcutChanged() {
            const saved = plasmoid.configuration.recopyShortcut
            if (generalPage.cfg_recopyShortcut === generalPage.savedRecopyShortcut) {
                generalPage.cfg_recopyShortcut = saved
                // Choosing a key in the field replaced its binding.
                recopyShortcut.keySequence = Qt.binding(function() { return generalPage.cfg_recopyShortcut })
            }
            generalPage.savedRecopyShortcut = saved
        }
    }

    // Automatic backups store files and need the optional native module.
    readonly property bool backupHistoryAvailable: {
        try {
            const probe = Qt.createQmlObject(
                "import io.github.fooftilly.kopypast.fileio 1.0; BackupHistory {}",
                generalPage, "OptionalBackupHistoryProbe")
            probe.destroy()
            return true
        } catch (error) {
            return false
        }
    }

    // The global shortcut needs the native module built with KGlobalAccel.
    // The unregistered probe also looks up which action holds a key.
    readonly property var globalShortcutProbe: {
        try {
            return Qt.createQmlObject(
                "import io.github.fooftilly.kopypast.fileio 1.0; GlobalShortcut {}",
                generalPage, "OptionalGlobalShortcutProbe")
        } catch (error) {
            return null
        }
    }
    readonly property bool globalShortcutAvailable: globalShortcutProbe !== null
    // Matches the action main.qml registers for this widget.
    readonly property string recopyActionName: "recopy-last-snippet-"
        + (plasmoid.containment ? plasmoid.containment.id : 0) + "-" + plasmoid.id
    readonly property string recopyConflict: globalShortcutAvailable && cfg_recopyShortcut !== ""
        ? globalShortcutProbe.conflictFor(cfg_recopyShortcut, "io.github.fooftilly.kopypast", recopyActionName)
        : ""

    readonly property bool isPanel: plasmoid.formFactor === 2 || plasmoid.formFactor === 3

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true

        Kirigami.FormLayout {
            wideMode: true

            Item { implicitHeight: Kirigami.Units.largeSpacing }

            ColumnLayout {
                Kirigami.FormData.isSection: true

                Kirigami.Heading {
                    text: i18n("Appearance")
                    level: 2
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                }

                Label {
                    text: i18n("Configure how the widget looks")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                }
            }

            Item { implicitHeight: Kirigami.Units.smallSpacing }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing
                visible: isPanel

                CheckBox {
                    id: useSymbolicIcon
                    text: i18n("Monochrome icon")
                    visible: isPanel
                    enabled: visible
                }

                Label {
                    text: i18n("Use a monochrome icon that matches the color scheme")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    leftPadding: useSymbolicIcon.indicator.width + useSymbolicIcon.spacing
                    visible: isPanel
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                CheckBox {
                    id: showSearchField
                    text: i18n("Enable search bar")
                }

                Label {
                    text: i18n("Show a search field at the top of the widget")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    leftPadding: showSearchField.indicator.width + showSearchField.spacing
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                CheckBox {
                    id: showToolbarPanel
                    text: i18n("Show bottom toolbar")
                }

                Label {
                    text: i18n("Place a toolbar with counter and buttons at the bottom")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    leftPadding: showToolbarPanel.indicator.width + showToolbarPanel.spacing
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                CheckBox {
                    id: showOnlyTitles
                    text: i18n("Hide snippet previews")
                }

                Label {
                    text: i18n("Show only snippet titles without content previews")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    leftPadding: showOnlyTitles.indicator.width + showOnlyTitles.spacing
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                CheckBox {
                    id: showNewBadges
                    text: i18n("Mark new snippets")
                }

                Label {
                    text: i18n("Highlight newly added snippets until first use")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    leftPadding: showNewBadges.indicator.width + showNewBadges.spacing
                }
            }

            Item { implicitHeight: Kirigami.Units.largeSpacing }

            Kirigami.Separator {
                Kirigami.FormData.isSection: true
            }

            Item { implicitHeight: Kirigami.Units.largeSpacing }

            ColumnLayout {
                Kirigami.FormData.isSection: true

                Kirigami.Heading {
                    text: i18n("Functionality")
                    level: 2
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                }

                Label {
                    text: i18n("Configure behavior and limitations")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                }
            }

            Item { implicitHeight: Kirigami.Units.smallSpacing }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                Label {
                    text: i18n("Default snippet template:")
                    Layout.alignment: Qt.AlignTop
                }

                ScrollView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Kirigami.Units.gridUnit * 4
                    Layout.maximumHeight: Kirigami.Units.gridUnit * 6

                    ExactTextArea {
                        id: defaultTemplate
                        objectName: "defaultTemplate"
                        onTextChanged: generalPage.cfg_defaultTemplate = exactText()
                        placeholderText: i18n("Enter text for new snippets (optional)")
                        Accessible.name: i18n("Default snippet template:")
                        wrapMode: TextEdit.Wrap
                        background: null
                    }
                }

                Label {
                    text: i18n("This text will be pre-filled when creating new snippets")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                }
            }

            Item { implicitHeight: Kirigami.Units.smallSpacing }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                RowLayout {
                    spacing: Kirigami.Units.smallSpacing

                    Label {
                        text: i18n("Maximum number of snippets:")
                        Layout.alignment: Qt.AlignVCenter
                    }

                    SpinBox {
                        id: maxSnippetsSpinner
                        from: 10
                        to: 100
                        stepSize: 5
                        Layout.alignment: Qt.AlignVCenter
                    }
                }

                Label {
                    text: i18n("Limit the number of snippets for optimal performance")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                }
            }

            Item { implicitHeight: Kirigami.Units.smallSpacing }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing
                visible: isPanel

                RowLayout {
                    spacing: Kirigami.Units.smallSpacing

                    Label {
                        text: i18n("Close delay after copy:")
                        Layout.alignment: Qt.AlignVCenter
                    }

                    ComboBox {
                        id: closeAfterCopyCombo
                        model: [
                            i18n("Instant"),
                            i18n("700 ms"),
                            i18n("1 second"),
                            i18n("1.5 seconds")
                        ]
                        Layout.alignment: Qt.AlignVCenter
                    }
                }

                Label {
                    text: i18n("Delay auto-close after copying a snippet")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                }
            }

            Item { implicitHeight: Kirigami.Units.smallSpacing }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing
                visible: isPanel

                CheckBox {
                    id: closeOnFocusLoss
                    text: i18n("Close when another window gets focus")
                }

                Label {
                    Layout.fillWidth: true
                    text: i18n("Turn off to keep the popup open when focus moves away, for example when focus follows the mouse. It then closes once the pointer has stayed outside it for a moment, after copying, with Escape, or with its shortcut.")
                    wrapMode: Text.Wrap
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    leftPadding: closeOnFocusLoss.indicator.width + closeOnFocusLoss.spacing
                }
            }

            Item { implicitHeight: Kirigami.Units.smallSpacing }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                RowLayout {
                    Label {
                        text: i18n("Sort snippets:")
                    }

                    ComboBox {
                        id: sortMode
                        model: [
                            i18n("Manual order"),
                            i18n("Most used"),
                            i18n("Recently used"),
                            i18n("Recently created"),
                            i18n("Alphabetical")
                        ]
                        currentIndex: cfg_sortMode >= 0 && cfg_sortMode < count ? cfg_sortMode : 0
                        onActivated: function(index) { cfg_sortMode = index }
                    }
                }

                Label {
                    text: i18n("Favorites always appear first")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                CheckBox {
                    id: useKbdNavigation
                    text: i18n("Keyboard navigation")
                }

                Label {
                    text: i18n("Use the keyboard keys to navigate and select snippets")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    leftPadding: useKbdNavigation.indicator.width + useKbdNavigation.spacing
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                CheckBox {
                    id: clearSearchOnCopy
                    text: i18n("Clear search on copy")
                }

                Label {
                    text: i18n("Clear the search field after a snippet is copied")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    leftPadding: clearSearchOnCopy.indicator.width + clearSearchOnCopy.spacing
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                CheckBox {
                    id: fuzzySearch
                    text: i18n("Tolerate typos in search")
                }

                Label {
                    text: i18n("Also show snippets that differ by one letter from words of four or more letters, after exact matches")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    leftPadding: fuzzySearch.indicator.width + fuzzySearch.spacing
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                CheckBox {
                    id: handleVariables
                    text: i18n("Variable processing")
                }

                Label {
                    text: i18n("Handle available variables in the snippet text")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    leftPadding: handleVariables.indicator.width + handleVariables.spacing
                }
            }

            Item { implicitHeight: Kirigami.Units.largeSpacing }

            ColumnLayout {
                Kirigami.FormData.isSection: true

                Kirigami.Heading {
                    text: i18n("Shortcuts")
                    level: 2
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                RowLayout {
                    Label {
                        text: i18n("Copy the last used snippet again:")
                    }

                    KQuickControls.KeySequenceItem {
                        id: recopyShortcut
                        objectName: "recopyShortcut"
                        enabled: generalPage.globalShortcutAvailable
                        // QML converts the stored text to a key sequence, as
                        // Plasma's own shortcut page does; qmllint cannot see that.
                        keySequence: generalPage.cfg_recopyShortcut // qmllint disable incompatible-type
                        onCaptureFinished: {
                            if (keySequence !== generalPage.cfg_recopyShortcut)
                                generalPage.cfg_recopyShortcut = keySequence
                        }
                    }
                }

                Label {
                    objectName: "recopyShortcutConflict"
                    visible: generalPage.recopyConflict !== ""
                    text: i18n("This key is already used by “%1”, so it will not copy the last snippet. Choose another key or change that shortcut in System Settings.", generalPage.recopyConflict)
                    textFormat: Text.PlainText
                    color: Kirigami.Theme.negativeTextColor
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }

                Label {
                    text: generalPage.globalShortcutAvailable
                        ? i18n("Copies the snippet you copied or dragged most recently, without opening the popup. A snippet with fields opens the popup to fill them in. You can also change this key in System Settings → Shortcuts.")
                        : i18n("Needs the optional native module built with KDE global shortcut support (see the README).")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }

            Item { implicitHeight: Kirigami.Units.largeSpacing }

            ColumnLayout {
                Kirigami.FormData.isSection: true

                Kirigami.Heading {
                    text: i18n("Backups")
                    level: 2
                    Layout.leftMargin: Kirigami.Units.largeSpacing
                }
            }

            ColumnLayout {
                Layout.leftMargin: Kirigami.Units.largeSpacing

                CheckBox {
                    id: autoBackup
                    objectName: "autoBackup"
                    text: i18n("Keep automatic backup history")
                    enabled: generalPage.backupHistoryAvailable || checked
                }

                Label {
                    text: generalPage.backupHistoryAvailable
                        ? i18n("Before you change snippets, save a snapshot at most every 10 minutes. Keeps up to 20 snapshots, 30 days and 5 MiB per library, unencrypted in your home folder and readable only by you. Restore them from Snippets → History.")
                        : i18n("Needs the <a href=\"%1\">optional native module</a>.", "https://github.com/Fooftilly/kopypast#optional-file-backups")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    leftPadding: autoBackup.indicator.width + autoBackup.spacing
                    onLinkActivated: function(link) { Qt.openUrlExternally(link) }
                }
            }
        }
    }
}