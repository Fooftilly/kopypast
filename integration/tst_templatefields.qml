/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick
import QtQuick.Controls
import QtTest
import "../package/contents/ui" as Local

Item {
    id: fixture
    // As large as the applet popup in a panel.
    width: 450
    height: 620

    function i18n(text) { return text }

    Local.VariableHandler { id: handler }
    Local.TemplateFieldsDialog {
        id: editor
        parent: fixture
        anchors.centerIn: parent
        width: 430
        height: 500
        processor: handler
    }

    // Sized the way the applet popup sizes it (main.qml). The test window
    // itself is as large as a panel popup, so FittedDialog fits it to that.
    Local.TemplateFieldsDialog {
        id: fitted
        parent: fixture
        preferredWidth: Math.min(parent.width, 18 * 28)
        preferredHeight: Math.min(implicitHeight, parent.height)
        processor: handler
    }

    SignalSpy {
        id: fittedCopied
        target: fitted
        signalName: "copyRequested"
    }

    SignalSpy {
        id: copied
        target: editor
        signalName: "copyRequested"
    }

    TestCase {
        name: "TemplateDialogInteraction"
        when: windowShown

        function init() {
            copied.clear()
        }

        function cleanup() {
            for (const dialog of [editor, fitted]) {
                if (dialog.visible)
                    dialog.reject()
                tryCompare(dialog, "visible", false)
            }
        }

        function openTemplate(id, text) {
            editor.openTemplate(id, text, handler.placeholderNames(text))
            tryCompare(editor, "opened", true)
        }

        function test_acceptSnapshot() {
            openTemplate("a", "{{PROJECT}} / {{PR_NUMBER}} / {{PROJECT}} {ISO_DATE}")
            compare(editor.fieldNames, ["PROJECT", "PR_NUMBER"])
            const first = findChild(editor.contentItem, "templateField_PROJECT")
            const second = findChild(editor.contentItem, "templateField_PR_NUMBER")
            const preview = findChild(editor.contentItem, "resolvedTemplatePreview")
            verify(first !== null && second !== null && preview !== null)
            tryCompare(first, "activeFocus", true)
            // Exercise the actual text-field input path and live preview.
            for (const character of "kopypast")
                keyClick(character)
            tryCompare(first, "text", "kopypast")
            second.forceActiveFocus()
            keyClick("5")
            keyClick("4")
            tryCompare(second, "text", "54")
            const expected = "kopypast / 54 / kopypast " + Qt.formatDate(editor.previewTime, "yyyy-MM-dd")
            compare(editor.resolvedText, expected)
            compare(preview.text, expected)
            compare(copied.count, 0)
            editor.accept()
            tryCompare(copied, "count", 1)
            compare(copied.signalArguments[0].length, 2)
            compare(copied.signalArguments[0][0], "a")
            compare(copied.signalArguments[0][1], expected)
            tryCompare(editor, "visible", false)
            tryCompare(editor, "snippetId", "")
            compare(editor.fieldNames, [])
            compare(editor.values, {})
        }

        // Every control must have a size and lie inside the dialog's visible
        // content, or the user types into a field they cannot see.
        function verifyShown(item, label) {
            verify(item !== null, label + " not found")
            verify(item.visible, label + " is hidden")
            // The layout settles a frame or two after the dialog opens.
            tryVerify(function() { return item.width > fitted.contentItem.width / 2 && item.height > 0 }, 2000,
                      label + " is " + item.width + "x" + item.height + " in " + fitted.contentItem.width)
            const box = item.mapToItem(fitted.contentItem, 0, 0, item.width, item.height)
            verify(box.x >= 0 && box.y >= 0 && box.x + box.width <= fitted.contentItem.width + 0.5
                   && box.y + box.height <= fitted.contentItem.height + 0.5,
                   label + " at " + JSON.stringify(box) + " outside " + fitted.contentItem.width + "x" + fitted.contentItem.height)
        }

        function test_fieldsAreShownInThePopup() {
            compare(fitted.hostWindow.width, 450)
            compare(fitted.hostWindow.height, 620)
            fitted.openTemplate("f", "Hello {{NAME}}", ["NAME"])
            tryCompare(fitted, "opened", true)
            const field = findChild(fitted.contentItem, "templateField_NAME")
            const preview = findChild(fitted.contentItem, "resolvedTemplatePreview")
            verifyShown(field, "NAME field")
            verifyShown(preview, "Resolved text")
            tryCompare(field, "activeFocus", true)
            keyClick("N")
            keyClick("i")
            tryCompare(field, "text", "Ni")
            compare(preview.text, "Hello Ni")
            // Enter in the field copies, like OK.
            fittedCopied.clear()
            keyClick(Qt.Key_Return)
            tryCompare(fittedCopied, "count", 1)
            compare(fittedCopied.signalArguments[0][1], "Hello Ni")
            tryCompare(fitted, "visible", false)
        }

        function test_cancelAndReopen() {
            openTemplate("a", "{{FIELD}}")
            editor.setValue("FIELD", "unsaved")
            compare(editor.resolvedText, "unsaved")
            editor.reject()
            tryCompare(editor, "visible", false)
            tryCompare(editor, "snippetId", "")
            compare(copied.count, 0)
            openTemplate("b", "{{FIELD}} {{NEW_FIELD}}")
            compare(editor.values, {FIELD:"", NEW_FIELD:""})
            compare(editor.resolvedText, " ")
            editor.reject()
            tryCompare(editor, "visible", false)
            compare(copied.count, 0)
        }

        function test_slashField() {
            const text = "Review PR in {{OWNER/REPOSITORY}}."
            openTemplate("slash", text)
            compare(editor.fieldNames, ["OWNER/REPOSITORY"])
            const field = findChild(editor.contentItem, "templateField_OWNER/REPOSITORY")
            verify(field !== null)
            tryCompare(field, "activeFocus", true)
            for (const character of "example/project")
                keyClick(character)
            tryCompare(field, "text", "example/project")
            compare(editor.resolvedText, "Review PR in example/project.")
            editor.reject()
            tryCompare(editor, "visible", false)
            compare(copied.count, 0)

            openTemplate("slash", text)
            editor.setValue("OWNER/REPOSITORY", "example/project")
            editor.accept()
            tryCompare(copied, "count", 1)
            compare(copied.signalArguments[0][1], "Review PR in example/project.")
        }

        function test_emptyAndLiteral() {
            openTemplate("empty", "{{FIELD}}")
            editor.accept()
            tryCompare(copied, "count", 1)
            compare(copied.signalArguments[0].length, 2)
            compare(copied.signalArguments[0][0], "empty")
            compare(copied.signalArguments[0][1], "")
            tryCompare(editor, "visible", false)
            tryCompare(editor, "snippetId", "")
            copied.clear()
            openTemplate("literal", "{{FIELD}}")
            editor.setValue("FIELD", "<b>{YEAR} {{OTHER}}</b>")
            editor.accept()
            tryCompare(copied, "count", 1)
            compare(copied.signalArguments[0].length, 2)
            compare(copied.signalArguments[0][0], "literal")
            compare(copied.signalArguments[0][1], "<b>{YEAR} {{OTHER}}</b>")
        }
    }
}
