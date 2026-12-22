# SPDX-FileCopyrightText: 2026 Kopypast contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Icon-only buttons and text fields need a name for screen readers."""
from pathlib import Path
import re
import unittest

UI = Path(__file__).resolve().parents[1] / "package/contents/ui"
OBJECT = re.compile(r"^\s*(?:\w+:\s*)?(?:\w+\.)?([A-Z]\w*)\s*\{")
BUTTONS = {"Button", "ToolButton", "RoundButton"}
FIELDS = {"TextField", "TextArea", "SearchField", "ExactTextArea"}
# Defines a field that is named where it is used.
DEFINITIONS = {"ExactTextArea.qml"}


def objects(source):
    """Yields (line number, type, own lines) of every multi-line object.

    Own lines leave out nested blocks, so a name set on a child does not
    count for its parent.
    """
    stack = []
    for number, line in enumerate(source.splitlines(), 1):
        code = re.sub(r'"(?:\\.|[^"\\])*"', '""', line)
        code = re.sub(r"/(?:\\.|\[[^\]]*\]|[^/\\\s*[])+/", "", code).split("//")[0]
        depth = code.count("{") - code.count("}")
        if depth > 0:
            match = OBJECT.match(line)
            stack.append((number, match.group(1) if match else "", []))
            stack.extend((number, "", []) for _ in range(depth - 1))
        elif depth < 0:
            for _ in range(-depth):
                yield stack.pop()
        elif stack:
            stack[-1][2].append(line.strip())


def unnamed(source):
    for number, kind, lines in objects(source):
        def has(name):
            return any(line.startswith(name + ":") for line in lines)
        icon_only = kind in BUTTONS and (
            any("IconOnly" in line for line in lines) or (has("icon.name") and not has("text")))
        if (icon_only or kind in FIELDS) and not has("Accessible.name"):
            yield number, kind


class AccessibleNamesTest(unittest.TestCase):
    def test_controls_have_names(self):
        missing = [f"{path.name}:{number}: {kind} has no Accessible.name"
                   for path in sorted(UI.glob("*.qml")) if path.name not in DEFINITIONS
                   for number, kind in unnamed(path.read_text(encoding="utf-8"))]
        self.assertEqual(missing, [], "\n" + "\n".join(missing))

    def test_reports_unnamed_controls(self):
        source = """
Item {
    ToolButton {
        icon.name: "edit"
        display: ToolButton.IconOnly
        ToolTip.text: "Edit"
        Label {
            Accessible.name: "child"
        }
    }
    Button {
        icon.name: "edit"
    }
    Button {
        icon.name: "edit"
        text: "Edit"
    }
    Controls.TextArea {
        placeholderText: "{"
    }
    TextField {
        Accessible.name: "Name"
    }
}
"""
        self.assertEqual(list(unnamed(source)), [(3, "ToolButton"), (11, "Button"), (18, "TextArea")])


if __name__ == "__main__":
    unittest.main()
