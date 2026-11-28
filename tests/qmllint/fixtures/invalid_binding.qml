/*
    SPDX-FileCopyrightText: 2026 Kopypast contributors
    SPDX-License-Identifier: GPL-3.0-or-later
*/
import QtQuick

// Known-bad QML for the qmllint self-test. It is never loaded: each binding
// below must be reported with the category in its comment.
Item {
    // incompatible-type: a string bound to a number property.
    width: "wide"

    Rectangle {
        // missing-property: Rectangle has "color", not "colour".
        colour: "red"
    }

    // import: there is no such type (qmllint reports unknown types under
    // its import category).
    NoSuchType {}
}
