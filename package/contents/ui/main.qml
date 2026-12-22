/*
    SPDX-FileCopyrightText: 2025 Vladimir Kosolapov
    SPDX-License-Identifier: GPL-3.0-or-later
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import "." as Local
import "historykey.js" as HistoryKey

PlasmoidItem {
    id: root

    preferredRepresentation: isPanel ? compactRepresentation : fullRepresentation
    // Plasma owns registration, conflict handling and activation of per-instance shortcuts.
    activationTogglesExpanded: true

    property bool isCopied: false
    property bool localStorageLimitReached: false
    property string searchQuery: ""
    readonly property bool isPanel: plasmoid.formFactor === 2 || plasmoid.formFactor === 3
    readonly property var closeDelayValues: [0, 700, 1000, 1500]
    // Pinning keeps the popup open in every case; turning off closing on
    // focus loss only keeps it open when another window takes focus.
    // Configuration keys are dynamic properties that qmllint cannot see.
    hideOnWindowDeactivate: !plasmoid.configuration.isPinned && plasmoid.configuration.closeOnFocusLoss // qmllint disable missing-property
        && !editingDraft
    // The snippet editor holds unsaved text. The popup then stays open when
    // another window gets focus, so the user can look something up there.
    property bool editingDraft: false

    // Optional native backend for an opt-in shared library. Without the
    // module, a saved shared selection stays blocked instead of silently
    // writing to this widget's own snippets.
    property var sharedLibraryBackend: null

    Local.LibraryStorageRouter {
        id: libraryRouter
        backend: root.sharedLibraryBackend
        enforceLocalConfigBudget: true
        onLocalConfigBudgetRejected: root.localStorageLimitReached = true
        onSelectedLibraryChanged: lastSnippetCopier.forgetUse()
        Component.onCompleted: {
            try {
                root.sharedLibraryBackend = Qt.createQmlObject(
                    "import io.github.fooftilly.kopypast.fileio 1.0; SharedLibrary {}",
                    libraryRouter, "OptionalSharedLibrary")
            } catch (error) {
                root.sharedLibraryBackend = null
            }
            localConfig = plasmoid.configuration.snippets
            restoreSelection(plasmoid.configuration.sharedLibrary)
            if (plasmoid.configuration.sortMode === -1) {
                plasmoid.configuration.sortMode = plasmoid.configuration.sortByUsage ? 1 : 0
                plasmoid.configuration.sortByUsage = false
            }
        }
        onLocalConfigChanged: {
            root.localStorageLimitReached = false
            plasmoid.configuration.snippets = localConfig
        }
    }

    Local.ClipboardWriter {
        id: clipboardWriter
    }

    // Opt-in automatic snapshots of the library the popup shows.
    property var backupHistory: null
    Local.AutoBackup {
        id: autoBackup
        history: root.backupHistory
        store: libraryRouter.activeStore
        libraryKey: HistoryKey.forLibrary(libraryRouter.selectedLibrary, plasmoid.configuration.backupHistoryKey)
        enabled: plasmoid.configuration.autoBackup
        Component.onCompleted: {
            try {
                root.backupHistory = Qt.createQmlObject(
                    "import io.github.fooftilly.kopypast.fileio 1.0; BackupHistory {}",
                    autoBackup, "OptionalBackupHistory")
            } catch (error) {
                root.backupHistory = null
            }
            if (plasmoid.configuration.backupHistoryKey === "")
                plasmoid.configuration.backupHistoryKey = HistoryKey.create()
        }
    }

    // A system-wide shortcut that copies the most recently used snippet
    // again without opening the popup. It needs the native module built
    // with KGlobalAccel; the key is set in General settings or in System
    // Settings → Shortcuts, and both stay in step.
    property var recopyShortcut: null
    // A snippet with fields that the popup should ask for once it is shown.
    property string pendingTemplateId: ""

    Local.CopyNotification {
        id: copyNotification
    }

    Local.LastSnippetCopier {
        id: lastSnippetCopier
        store: root.snippetModel
        clipboard: clipboardWriter
        variables: variableHandler
        onCopied: function(snippetId) {
            root.isCopied = true
            resetTimer.restart()
            var snippet = root.snippetModel.get(root.snippetModel.indexOfId(snippetId))
            if (snippet)
                copyNotification.show(snippet.title)
        }
        onTemplateRequested: function(snippetId) {
            root.pendingTemplateId = snippetId
            root.expanded = true
        }
        // Nothing was copied yet, so let the user pick a snippet.
        onNothingToCopy: root.expanded = true
        Component.onCompleted: {
            try {
                root.recopyShortcut = Qt.createQmlObject(
                    "import io.github.fooftilly.kopypast.fileio 1.0; GlobalShortcut {}",
                    lastSnippetCopier, "OptionalGlobalShortcut")
            } catch (error) {
                root.recopyShortcut = null
                return
            }
            root.recopyShortcut.componentName = "io.github.fooftilly.kopypast"
            root.recopyShortcut.componentDisplayName = Qt.binding(function() { return Plasmoid.title })
            root.recopyShortcut.text = Qt.binding(function() {
                return i18n("Copy the last used snippet again")
            })
            // Plasma keeps an applet's ID unique within its containment.
            root.recopyShortcut.actionName = Qt.binding(function() {
                return "recopy-last-snippet-" + (Plasmoid.containment ? Plasmoid.containment.id : 0)
                    + "-" + Plasmoid.id
            })
            root.recopyShortcut.shortcut = Qt.binding(function() {
                return plasmoid.configuration.recopyShortcut // qmllint disable missing-property
            })
        }
    }

    Connections {
        target: root.recopyShortcut
        function onActivated() {
            lastSnippetCopier.trigger()
        }
        // Changed in System Settings → Shortcuts.
        function onShortcutChanged() {
            if (root.recopyShortcut.shortcut !== plasmoid.configuration.recopyShortcut) // qmllint disable missing-property
                plasmoid.configuration.recopyShortcut = root.recopyShortcut.shortcut // qmllint disable missing-property
        }
    }

    // Plasma reports a removed widget at once and an undone removal later. A
    // Plasma restart is no removal, so the widget then keeps its key.
    Connections {
        target: Plasmoid
        function onDestroyedChanged(removed) {
            // A module from an older release has no such property.
            if (root.recopyShortcut && "removed" in root.recopyShortcut)
                root.recopyShortcut.removed = removed
        }
    }

    // The store the popup shows: local snippets, or the selected library.
    readonly property var snippetModel: libraryRouter.activeStore
    readonly property bool storeWritable: libraryRouter.writable

    Local.LibraryStatusText {
        id: libraryStatusText
    }

    Local.SearchHighlighter {
        id: searchHighlighter
    }

    Local.VariableHandler {
        id: variableHandler
        processingEnabled: plasmoid.configuration.handleVariables
    }

    Connections {
        target: plasmoid.configuration
        function onSnippetsChanged() {
            libraryRouter.localConfig = plasmoid.configuration.snippets
        }
        function onSharedLibraryChanged() {
            libraryRouter.restoreSelection(plasmoid.configuration.sharedLibrary)
        }
    }

    Timer {
        id: resetTimer
        interval: 2000
        onTriggered: root.isCopied = false
    }

    Local.PopupCloseController {
        id: closeController
        expanded: root.expanded
        pinned: plasmoid.configuration.isPinned
        panel: root.isPanel
        delay: closeDelayValues[Math.max(0, Math.min(closeDelayValues.length - 1, plasmoid.configuration.closeAfterCopy))]
        // Configuration keys are dynamic properties that qmllint cannot see.
        closeWhenAway: !plasmoid.configuration.closeOnFocusLoss // qmllint disable missing-property
        onCloseRequested: root.expanded = false
    }

    compactRepresentation: Item {
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: Plasmoid.title
        Accessible.onPressAction: Plasmoid.activated()

        Keys.onPressed: function(event) {
            switch (event.key) {
            case Qt.Key_Space:
            case Qt.Key_Enter:
            case Qt.Key_Return:
            case Qt.Key_Select:
                Plasmoid.activated()
                event.accepted = true
                break
            }
        }

        Kirigami.Icon {
            anchors.fill: parent
            source: plasmoid.configuration.useSymbolicIcon
                ? (Kirigami.Theme.textColor.hslLightness < 0.5
                    ? Qt.resolvedUrl("../icons/io.github.fooftilly.kopypast-light.svg").toString()
                    : Qt.resolvedUrl("../icons/io.github.fooftilly.kopypast-dark.svg").toString())
                : Qt.resolvedUrl("../icons/io.github.fooftilly.kopypast.svg").toString()
            active: mouseArea.containsMouse
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.expanded = !root.expanded
        }
    }

    fullRepresentation: ColumnLayout {
        id: popupContent

        property var lastDeletion: null
        // An undo record belongs to the store it was removed from.
        Connections {
            target: libraryRouter
            function onSelectedLibraryChanged() {
                snippetActions.libraryChanged()
                popupContent.lastDeletion = null
                if (templateDialog.visible)
                    templateDialog.reject()
                if (editor.visible)
                    editor.storeReplaced = true
                if (deleteDialog.visible)
                    deleteDialog.reject()
                if (actionsMenu.visible)
                    actionsMenu.close()
            }
        }
        readonly property bool managing: editor.visible || deleteDialog.visible || actionsMenu.visible
        property string categoryKey: ""
        property string tagKey: ""
        readonly property var tagOptions: categoryFilter.tagOptions(snippetModel.snippets, i18n("All tags"), i18n("Untagged"))
        onTagOptionsChanged: {
            if (!tagOptions.some(function(option) { return option.key === tagKey }))
                tagKey = ""
        }
        readonly property var categoryOptions: categoryFilter.options(snippetModel.snippets, i18n("All categories"), i18n("Uncategorized"))

        Local.CategoryFilter {
            id: categoryFilter
        }

        onCategoryOptionsChanged: {
            if (!categoryOptions.some(function(option) { return option.key === categoryKey }))
                categoryKey = ""
        }

        function focusOnOpen() {
            if (!root.isPanel || !root.expanded || !visible)
                return
            // A draft kept from before the popup was closed.
            if (editor.visible) {
                editor.focusDraft()
                return
            }
            if (searchField.enabled)
                searchField.forceActiveFocus()
            else if (plasmoid.configuration.useKbdNavigation)
                snippetList.forceActiveFocus()
        }

        // The global shortcut asked for a snippet with fields.
        function openPendingTemplate() {
            if (root.pendingTemplateId === "" || (root.isPanel && !root.expanded))
                return
            var snippetId = root.pendingTemplateId
            root.pendingTemplateId = ""
            // An open dialog or menu keeps the popup; the request is
            // dropped rather than opening the fields dialog later.
            if (templateDialog.visible || managing)
                return
            var snippet = snippetModel.get(snippetModel.indexOfId(snippetId))
            if (snippet)
                snippetActions.copySnippet(snippet)
        }

        // Nobody could see or clear the query of a hidden search field.
        Connections {
            target: plasmoid.configuration
            function onShowSearchFieldChanged() {
                if (!plasmoid.configuration.showSearchField) {
                    searchField.clear()
                    root.searchQuery = ""
                }
            }
        }

        // The full representation may be created lazily, after expanded changes.
        Component.onCompleted: Qt.callLater(focusOnOpen)
        onVisibleChanged: {
            if (visible)
                Qt.callLater(focusOnOpen)
        }
        Connections {
            target: root
            function onPendingTemplateIdChanged() {
                Qt.callLater(popupContent.openPendingTemplate)
            }
            // Created by the expansion that the shortcut asked for.
            Component.onCompleted: Qt.callLater(popupContent.openPendingTemplate)
        }

        // Copy and drag semantics, separate from the layout below.
        Local.SnippetActions {
            id: snippetActions
            store: snippetModel
            clipboard: clipboardWriter
            variables: variableHandler
            popupCloser: closeController
            panel: root.isPanel
            pinned: plasmoid.configuration.isPinned
            clearSearchOnCopy: plasmoid.configuration.clearSearchOnCopy
            busy: templateDialog.visible || popupContent.managing
            onTemplateRequested: function(snippetId, text, names) {
                templateDialog.openTemplate(snippetId, text, names)
            }
            onUsed: function(snippetId) { lastSnippetCopier.noteUse(snippetId) }
            onCopyConfirmed: {
                root.isCopied = true
                resetTimer.restart()
            }
            onClearSearchRequested: {
                searchField.clear()
                root.searchQuery = ""
            }
        }

        readonly property bool toolbarShown: plasmoid.configuration.showToolbarPanel
        readonly property bool canAdd: root.storeWritable && !limitReached

        function undoDeletion() {
            snippetModel.undoRemoval(lastDeletion)
            // Also set when the snippet was already back, for example from a
            // backup. A failed write keeps the undo.
            if (lastDeletion && lastDeletion.undone)
                lastDeletion = null
        }

        readonly property bool limitReached: snippetModel.count >= plasmoid.configuration.maxSnippets
        readonly property string limitText: i18np("The limit of %1 snippet is reached. Raise it in the settings under General → Maximum number of snippets.",
                                                  "The limit of %1 snippets is reached. Raise it in the settings under General → Maximum number of snippets.",
                                                  plasmoid.configuration.maxSnippets)
        // Set when the user tried to add a snippet at the limit.
        property bool limitNotice: false
        onLimitReachedChanged: limitNotice = false

        function addSnippet() {
            if (limitReached)
                limitNotice = true
            else
                showEditor("")
        }

        function showEditor(id) {
            closeController.cancelPending()
            if (id === "")
                editor.createSnippet()
            else
                editor.editSnippet(snippetModel.indexOfId(id))
        }

        Kirigami.Action {
            id: addAction
            icon.name: "list-add"
            text: i18n("Add Snippet")
            enabled: root.storeWritable
            onTriggered: popupContent.addSnippet()
        }

        Local.SnippetDialog {
            id: editor
            parent: popupContent
            preferredWidth: Math.min(parent.width, Kirigami.Units.gridUnit * 28)
            preferredHeight: Math.min(parent.height, Kirigami.Units.gridUnit * 30)
            store: snippetModel
            maximumSnippets: plasmoid.configuration.maxSnippets
            defaultTemplate: plasmoid.configuration.defaultTemplate
            processVariables: plasmoid.configuration.handleVariables
            recoverStore: function() { return libraryRouter.refresh() }
            recoverAvailable: libraryRouter.shared
        }

        Menu {
            id: actionsMenu
            property string snippetId: ""
            readonly property int snippetIndex: snippetModel.indexOfId(snippetId)
            MenuItem {
                text: i18n("Edit")
                enabled: actionsMenu.snippetIndex >= 0 && root.storeWritable
                onTriggered: popupContent.showEditor(actionsMenu.snippetId)
            }
            MenuItem {
                objectName: "favoriteMenuItem"
                readonly property bool favorite: actionsMenu.snippetIndex >= 0
                    && snippetModel.get(actionsMenu.snippetIndex).favorite
                text: favorite ? i18n("Remove from favorites") : i18n("Add to favorites")
                enabled: actionsMenu.snippetIndex >= 0 && root.storeWritable
                onTriggered: snippetModel.setFavorite(actionsMenu.snippetId, !favorite)
            }
            MenuItem {
                text: i18n("Duplicate")
                // Stays enabled at the limit, to explain it.
                enabled: actionsMenu.snippetIndex >= 0 && root.storeWritable
                onTriggered: {
                    if (popupContent.limitReached) {
                        popupContent.limitNotice = true
                        return
                    }
                    var item = snippetModel.get(actionsMenu.snippetIndex)
                    if (item)
                        snippetModel.append({title: item.title + " " + i18n("(copy)"),
                            text: item.text, category: item.category, tags: item.tags})
                }
            }
            MenuItem {
                text: i18n("Delete")
                enabled: actionsMenu.snippetIndex >= 0 && root.storeWritable
                onTriggered: {
                    deleteDialog.confirm(actionsMenu.snippetId)
                }
            }
            // What the toolbar offers otherwise. Hidden items keep their
            // height in a menu, so give them none.
            MenuSeparator {
                visible: !popupContent.toolbarShown
                height: visible ? implicitHeight : 0
            }
            MenuItem {
                text: i18n("Add Snippet")
                visible: !popupContent.toolbarShown
                height: visible ? implicitHeight : 0
                // Stays enabled at the limit, to explain it.
                enabled: root.storeWritable
                onTriggered: popupContent.addSnippet()
            }
            MenuItem {
                text: i18n("Keep Open")
                visible: !popupContent.toolbarShown && root.isPanel
                height: visible ? implicitHeight : 0
                checkable: true
                checked: plasmoid.configuration.isPinned
                onTriggered: plasmoid.configuration.isPinned = !plasmoid.configuration.isPinned
            }
        }

        Local.FittedDialog {
            id: deleteDialog
            parent: popupContent
            preferredWidth: Math.min(parent.width, Kirigami.Units.gridUnit * 22)
            property string snippetId: ""
            // The record as the user saw it when asked to confirm.
            property string confirmedFields: ""
            property bool changedBeforeConfirmation: false
            title: i18n("Delete snippet?")
            modal: true
            standardButtons: Dialog.Ok | Dialog.Cancel
            contentItem: Label {
                text: popupContent.toolbarShown
                    ? (deleteDialog.changedBeforeConfirmation
                        ? i18n("This snippet changed in another widget. Delete the updated snippet? You can undo the deletion from the toolbar.")
                        : i18n("Delete the selected snippet? You can undo the deletion from the toolbar."))
                    : (deleteDialog.changedBeforeConfirmation
                        ? i18n("This snippet changed in another widget. Delete the updated snippet? You can undo the deletion from the message that appears.")
                        : i18n("Delete the selected snippet? You can undo the deletion from the message that appears."))
                wrapMode: Text.Wrap
            }
            function confirm(id, changed = false) {
                var item = snippetModel.get(snippetModel.indexOfId(id))
                if (!item)
                    return
                snippetId = id
                confirmedFields = snippetModel.editableFields(item)
                changedBeforeConfirmation = changed
                open()
            }
            onAccepted: {
                var result = snippetModel.removeConfirmed(snippetId, confirmedFields)
                if (result.status === "ok")
                    popupContent.lastDeletion = result.deletion
                else if (result.status === "changed")
                    Qt.callLater(confirm, snippetId, true)
            }
        }

        Local.TemplateFieldsDialog {
            id: templateDialog
            parent: popupContent
            preferredWidth: Math.min(parent.width, Kirigami.Units.gridUnit * 28)
            preferredHeight: Math.min(implicitHeight, parent.height)
            processor: variableHandler
            onCopyRequested: function(snippetId, resolvedText) {
                snippetActions.copyTemplateResult(snippetId, resolvedText)
            }
        }

        Layout.minimumWidth: Kirigami.Units.gridUnit * 14
        Layout.minimumHeight: Kirigami.Units.gridUnit * 18
        Layout.preferredWidth: Kirigami.Units.gridUnit * 20
        Layout.preferredHeight: Kirigami.Units.gridUnit * 28
        Layout.maximumWidth: isPanel ? Kirigami.Units.gridUnit * 28 : root.width
        Layout.maximumHeight: isPanel ? Kirigami.Units.gridUnit * 42 : root.height

        Keys.forwardTo: [snippetList]

        // Tells the close controller when the popup was left for another
        // window, for closing with focus loss turned off.
        HoverHandler {
            id: popupHover
        }
        Binding {
            target: root
            property: "editingDraft"
            value: editor.hasUnsavedText
        }
        Binding {
            target: closeController
            property: "pointerInside"
            value: popupHover.hovered
        }
        Binding {
            target: closeController
            property: "windowActive"
            value: popupContent.Window.active
        }
        Binding {
            target: closeController
            property: "holding"
            value: templateDialog.visible || popupContent.managing || snippetActions.dragging
        }
        focus: !plasmoid.configuration.showSearchField || !searchField.enabled

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            objectName: "sharedLibraryStatus"
            visible: libraryRouter.shared && libraryStatusText.message(libraryRouter.status) !== ""
            type: libraryRouter.status === "conflict" || libraryRouter.status === "busy"
                ? Kirigami.MessageType.Warning : Kirigami.MessageType.Error
            text: libraryStatusText.message(libraryRouter.status)
            actions: [
                Kirigami.Action {
                    icon.name: "view-refresh"
                    text: i18n("Refresh")
                    // Refresh rereads the file; it never overwrites it.
                    onTriggered: libraryRouter.refresh()
                }
            ]
        }

        // The service gave the configured key to another action.
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            objectName: "recopyShortcutConflict"
            visible: root.recopyShortcut !== null && root.recopyShortcut.status === "conflict"
            type: Kirigami.MessageType.Warning
            text: visible
                ? i18n("Another action already uses %1, so it does not copy the last snippet. Choose another key in the settings.",
                    root.recopyShortcut.shortcut)
                : ""
        }

        Label {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            objectName: "rejectedChange"
            visible: text !== ""
            text: libraryStatusText.changeMessage(libraryRouter.rejectedChange)
            wrapMode: Text.WordWrap
            color: Kirigami.Theme.negativeTextColor
        }

        Label {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            visible: root.localStorageLimitReached
            text: i18n("Change not saved: local snippet storage is too large. Reduce the data or back up the snippets.")
            wrapMode: Text.WordWrap
            color: Kirigami.Theme.negativeTextColor
        }

        // Undo without the toolbar. Like the toolbar's button, it stays until
        // the deletion is undone or another one replaces it, unless closed.
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            objectName: "deletionNotice"
            visible: !popupContent.toolbarShown && popupContent.lastDeletion !== null
            type: Kirigami.MessageType.Information
            text: i18n("Snippet deleted")
            actions: [
                Kirigami.Action {
                    icon.name: "edit-undo"
                    text: i18n("Undo")
                    enabled: popupContent.canAdd
                    onTriggered: popupContent.undoDeletion()
                },
                Kirigami.Action {
                    icon.name: "dialog-close"
                    text: i18n("Close")
                    onTriggered: popupContent.lastDeletion = null
                }
            ]
        }

        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            objectName: "snippetLimitNotice"
            visible: popupContent.limitNotice
            type: Kirigami.MessageType.Information
            text: popupContent.limitText
            actions: [
                Kirigami.Action {
                    icon.name: "configure"
                    text: i18n("Configure")
                    onTriggered: {
                        popupContent.limitNotice = false
                        plasmoid.internalAction("configure").trigger()
                    }
                },
                Kirigami.Action {
                    icon.name: "dialog-close"
                    text: i18n("Close")
                    onTriggered: popupContent.limitNotice = false
                }
            ]
        }

        Kirigami.SearchField {
            id: searchField
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.smallSpacing
            placeholderText: i18n("Search for snippets...")
            Accessible.name: placeholderText
            onTextChanged: root.searchQuery = text
            selectByMouse: true
            persistentSelection: false
            Keys.onEscapePressed: {
                clear()
                root.expanded = false
            }
            Keys.onPressed: function(event) {
                if (!plasmoid.configuration.useKbdNavigation)
                    return
                if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                    snippetList.selectRelative(event.key === Qt.Key_Up ? -1 : 1)
                    event.accepted = true
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    snippetList.handleSelection()
                    event.accepted = true
                }
            }
            visible: plasmoid.configuration.showSearchField
            enabled: visible && snippetModel.count > 0
            focus: plasmoid.configuration.showSearchField && plasmoid.configuration.useKbdNavigation
        }

        ComboBox {
            id: categoryBox
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.smallSpacing
            Layout.rightMargin: Kirigami.Units.smallSpacing
            visible: popupContent.categoryOptions.length > 1
            model: popupContent.categoryOptions
            textRole: "label"
            valueRole: "key"
            currentIndex: Math.max(0, popupContent.categoryOptions.findIndex(function(option) {
                return option.key === popupContent.categoryKey
            }))
            Accessible.name: i18n("Filter by category")
            onActivated: function(index) {
                popupContent.categoryKey = popupContent.categoryOptions[index].key
            }
        }

        ComboBox {
            id: tagBox
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.smallSpacing
            Layout.rightMargin: Kirigami.Units.smallSpacing
            visible: popupContent.tagOptions.length > 1
            model: popupContent.tagOptions
            textRole: "label"
            valueRole: "key"
            currentIndex: Math.max(0, popupContent.tagOptions.findIndex(function(option) {
                return option.key === popupContent.tagKey
            }))
            Accessible.name: i18n("Filter by tag")
            onActivated: function(index) {
                popupContent.tagKey = popupContent.tagOptions[index].key
            }
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Local.SnippetList {
                id: snippetList
                records: categoryFilter.applyTag(
                    categoryFilter.apply(snippetModel.getFilteredSnippets(plasmoid.configuration.sortMode, root.searchQuery,
                            plasmoid.configuration.fuzzySearch),
                        popupContent.categoryKey), popupContent.tagKey)
                focus: plasmoid.configuration.useKbdNavigation && !searchField.enabled
                keyboardNavigation: plasmoid.configuration.useKbdNavigation
                canActivate: !templateDialog.visible && !popupContent.managing
                onActivated: function(snippet) { snippetActions.copySnippet(snippet) }

                Kirigami.PlaceholderMessage {
                    anchors.centerIn: parent
                    visible: snippetModel.count === 0
                    width: parent.width - (Kirigami.Units.largeSpacing * 4)
                    icon.source: Kirigami.Theme.textColor.hslLightness < 0.5
                        ? Qt.resolvedUrl("../icons/io.github.fooftilly.kopypast-light.svg").toString()
                        : Qt.resolvedUrl("../icons/io.github.fooftilly.kopypast-dark.svg").toString()
                    text: i18n("No snippets available")
                    explanation: i18n("Add snippets in the settings")
                    // Without a snippet there is no snippet menu to add from.
                    helpfulAction: popupContent.toolbarShown ? null : addAction
                }

                Kirigami.PlaceholderMessage {
                    anchors.centerIn: parent
                    visible: snippetModel.count > 0 && snippetList.count === 0
                    width: parent.width - (Kirigami.Units.largeSpacing * 4)
                    icon.name: "search"
                    icon.color: Kirigami.Theme.textColor
                    text: i18n("No matching snippets")
                    explanation: i18n("Try a different search term, category or tag")
                }

                delegate: Local.SnippetRow {
                    width: ListView.view.width
                    snippet: modelData
                    searchQuery: root.searchQuery
                    highlighter: searchHighlighter
                    showPreview: !plasmoid.configuration.showOnlyTitles
                    showNewBadge: plasmoid.configuration.showNewBadges
                    selected: plasmoid.configuration.useKbdNavigation && ListView.isCurrentItem
                    manageEnabled: root.storeWritable
                    resolveDragText: function() { return snippetActions.dragText(modelData) }
                    onActivated: function(snippet) { snippetActions.copySnippet(snippet) }
                    onManageRequested: function(snippetId) {
                        closeController.cancelPending()
                        actionsMenu.snippetId = snippetId
                        actionsMenu.popup()
                    }
                    onDragStarted: snippetActions.dragStarted()
                    onDragEnded: snippetActions.dragEnded()
                    onDropped: function(snippetId) { snippetActions.finishDrop(snippetId) }
                }
            }
        }

        Connections {
            target: root
            function onExpandedChanged() {
                if (root.expanded) {
                    snippetList.resetSelection()
                    Qt.callLater(popupContent.focusOnOpen)
                    Qt.callLater(popupContent.openPendingTemplate)
                } else {
                    popupContent.limitNotice = false
                    if (root.isPanel) {
                        if (templateDialog.visible)
                            templateDialog.reject()
                        // Unsaved text stays open for the next time.
                        if (editor.visible && !editor.hasUnsavedText)
                            editor.reject()
                        if (deleteDialog.visible)
                            deleteDialog.reject()
                        if (actionsMenu.visible)
                            actionsMenu.close()
                    }
                    if (plasmoid.configuration.isPinned)
                        return
                    snippetList.clearSelection()
                    if (plasmoid.configuration.clearSearchOnCopy) {
                        searchField.clear()
                        root.searchQuery = ""
                    }
                }
            }
        }

        ToolBar {
            Layout.fillWidth: true
            implicitHeight: Kirigami.Units.iconSizes.medium + Kirigami.Units.largeSpacing
            position: ToolBar.Footer
            visible: popupContent.toolbarShown

            RowLayout {
                anchors.fill: parent
                spacing: Kirigami.Units.smallSpacing

                Label {
                    Layout.leftMargin: Kirigami.Units.smallSpacing
                    text: libraryRouter.shared
                        ? i18np("%1 snippet in “%2”", "%1 snippets in “%2”", snippetModel.count, libraryRouter.selectedLibrary)
                        : i18np("%1 snippet", "%1 snippets", snippetModel.count)
                    textFormat: Text.PlainText
                    opacity: 0.6
                }

                Item { Layout.fillWidth: true }

                Label {
                    text: i18n("Copied!")
                    opacity: root.isCopied ? 1 : 0
                    color: Kirigami.Theme.textColor

                    Behavior on opacity {
                        NumberAnimation { duration: Kirigami.Units.shortDuration }
                    }
                }

                ToolButton {
                    objectName: "addSnippetButton"
                    icon.name: "list-add"
                    display: ToolButton.IconOnly
                    Accessible.name: i18n("Add Snippet")
                    Accessible.description: popupContent.limitReached ? popupContent.limitText : ""
                    ToolTip.text: popupContent.limitReached ? popupContent.limitText : Accessible.name
                    ToolTip.visible: hovered
                    // Stays enabled at the limit, to explain it.
                    enabled: root.storeWritable
                    opacity: popupContent.limitReached ? 0.5 : 1
                    onClicked: popupContent.addSnippet()
                }

                ToolButton {
                    icon.name: "edit-undo"
                    display: ToolButton.IconOnly
                    Accessible.name: i18n("Undo deletion")
                    ToolTip.text: Accessible.name
                    ToolTip.visible: hovered
                    visible: popupContent.lastDeletion !== null
                    enabled: visible && popupContent.canAdd
                    onClicked: popupContent.undoDeletion()
                }

                ToolButton {
                    id: configButton
                    icon.name: "configure"
                    display: ToolButton.IconOnly
                    onClicked: plasmoid.internalAction("configure").trigger()
                    Accessible.name: i18n("Configure")
                    ToolTip.text: Accessible.name
                    ToolTip.visible: hovered
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                    KeyNavigation.right: pinButton
                }

                ToolButton {
                    id: pinButton
                    icon.name: "window-pin"
                    display: ToolButton.IconOnly
                    checkable: true
                    checked: plasmoid.configuration.isPinned
                    down: checked
                    onToggled: plasmoid.configuration.isPinned = checked
                    Accessible.name: i18n("Keep Open")
                    ToolTip.text: Accessible.name
                    ToolTip.visible: hovered
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                    KeyNavigation.left: configButton
                    visible: isPanel
                    enabled: visible
                }
            }
        }
    }
}