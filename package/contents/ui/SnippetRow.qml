/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "." as Local

// One snippet in the popup: title, optional preview, favorite and "New"
// marks and the manage button. Clicking copies; dragging drops the text into
// another application. The row only reports intent; the popup acts on it.
Kirigami.SwipeListItem {
    id: row

    property var snippet: ({ id: "", title: "", text: "", favorite: false, isNew: false })
    property string searchQuery: ""
    // highlight(text, query, limit, fills) returning { text, highlighted }
    // and displayLimit(width), such as SearchHighlighter.
    property var highlighter: null
    property bool showPreview: true
    property bool showNewBadge: false
    property bool selected: false
    property bool manageEnabled: true
    // Returns the text to drop, or null when the snippet cannot be dragged.
    property var resolveDragText: function() { return null }

    signal activated(var snippet)
    signal manageRequested(string snippetId)
    signal dragStarted()
    signal dragEnded()
    signal dropped(string snippetId)

    function displayText(text, metrics) {
        // Labels show one elided line: process only the text that can be
        // seen at this width. Accessible names keep the full text.
        if (!highlighter)
            return { text: text, highlighted: false }
        // Bold text is wider, so measuring the regular font errs towards
        // showing the whole text.
        return highlighter.highlight(text, searchQuery, highlighter.displayLimit(width),
            function(shown) { return metrics.advanceWidth(shown) >= row.width })
    }

    FontMetrics { id: titleMetrics; font: titleLabel.font }
    FontMetrics { id: previewMetrics; font: previewLabel.font }

    implicitHeight: Kirigami.Units.iconSizes.large + Kirigami.Units.smallSpacing
    highlighted: selected

    contentItem: RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        ColumnLayout {
            Layout.fillWidth: true

            Label {
                id: titleLabel
                objectName: "snippetTitle"
                Layout.fillWidth: true
                readonly property var displayText: row.displayText(row.snippet.title, titleMetrics)
                text: displayText.text
                textFormat: displayText.highlighted ? Text.StyledText : Text.PlainText
                Accessible.name: row.snippet.title
                elide: Text.ElideRight
                maximumLineCount: 1
                // Keep text readable on the selection colour.
                color: row.highlighted ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
            }

            Label {
                id: previewLabel
                objectName: "snippetPreview"
                Layout.fillWidth: true
                readonly property var displayText: row.displayText(row.snippet.text, previewMetrics)
                text: displayText.text
                textFormat: displayText.highlighted ? Text.StyledText : Text.PlainText
                Accessible.name: row.snippet.text
                elide: Text.ElideRight
                maximumLineCount: 1
                color: row.highlighted ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                opacity: 0.7
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                visible: row.showPreview
            }
        }

        Kirigami.Icon {
            objectName: "favoriteIcon"
            visible: row.snippet.favorite === true
            source: "rating"
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
            Accessible.name: i18n("Favorite")
        }

        ToolButton {
            objectName: "manageButton"
            icon.name: "overflow-menu"
            display: ToolButton.IconOnly
            Accessible.name: i18n("Manage snippet")
            ToolTip.text: Accessible.name
            ToolTip.visible: hovered
            enabled: row.manageEnabled
            onClicked: row.manageRequested(row.snippet.id)
        }

        Rectangle {
            objectName: "newBadge"
            Layout.alignment: Qt.AlignVCenter
            Layout.rightMargin: Kirigami.Units.smallSpacing
            implicitWidth: badgeLabel.implicitWidth + Kirigami.Units.cornerRadius * 2
            implicitHeight: Math.round(Kirigami.Units.iconSizes.sizeForLabels * 1.3)
            radius: Kirigami.Units.cornerRadius
            color: Kirigami.Theme.positiveTextColor
            visible: row.showNewBadge && row.snippet.isNew === true

            Label {
                id: badgeLabel
                anchors.centerIn: parent
                text: i18n("New!")
                font.bold: true
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
            }
        }
    }

    onClicked: row.activated(row.snippet)

    // Drag the row into another application to drop its text.
    Local.SnippetDragSource {
        snippetId: row.snippet.id
        resolveText: row.resolveDragText
        onStarted: row.dragStarted()
        onEnded: row.dragEnded()
        onDropped: function(snippetId) { row.dropped(snippetId) }
    }
}
