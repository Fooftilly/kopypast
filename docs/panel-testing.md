# Panel testing

The widget behaves differently in a panel than on the desktop or in
`plasmoidviewer`. The popup is a separate window that Plasma places beside the
panel, closes when it loses focus, and can be pinned. This page lists what CI
covers in a real panel and what still needs a manual check on a current
desktop session.

## Automated: `integration/panel-session.sh`

CI starts `plasmashell` under KWin, replaces the default layout with one
left-edge panel that holds the installed widget, and drives the real pointer:

- X11: `kwin_x11` on Xvfb, input from `xdotool`
- Wayland: `kwin_wayland` on its virtual output, input from
  `integration/fake-input/kopypast-input`, a small client for KWin's
  `org_kde_kwin_fake_input` protocol

Every Qt client in the Wayland run uses Wayland. The receiving application is
`integration/drag-peer/Receiver.qml`, a separate process that KWin maximizes
next to the panel.

| Case | Checked |
| --- | --- |
| Clicking the panel icon opens the popup; clicking again closes it | popup state |
| Dragging a snippet into another application | exact `text/plain`: leading spaces, `{YEAR}` resolved, literal `<b>`, tab, Unicode, trailing newline |
| Accepted drop | one use, saved to the settings; an unpinned popup closes |
| Refused drop | nothing delivered, no use, the popup stays open once the pointer is back in it |
| Focus loss with closing on, unpinned | clicking another window closes the popup |
| Focus loss with closing off | the popup stays open while the pointer comes back, and closes once the pointer stays on the other window |
| Focus loss while pinned | the popup stays open |

In each focus case the popup must be the active window before the click, and
the click must make the other window active, so a click that never moved focus
fails the test.

Probes added only to the disposable installed copy report the popup state,
which window is active, positions, use counts and drag results. They also read settings from a file, so
the script can switch pinning and focus-loss closing between cases.
Everything else happens through real input.

Both runs use Debian 13 (Plasma 6.3, KWin 6.3). Arch's current Plasma cannot
run here: Plasma 6.8 has no X11 session, and its KWin needs a GPU render
device to composite, which CI containers do not have. Rendering is software
only.

## Manual: a current desktop session

Run this on a real Plasma session, Wayland first, plus X11 where the release
still offers it. Use real applications as receivers: Kate (a text editor) and
Konsole (a terminal). Add Kopypast to a panel, not the desktop.

Record the environment first. The native module is the optional compiled
part that adds file backups, shared libraries and backup history; see
[Optional file backups](../README.md#optional-file-backups) and
[packaging/README.md](../packaging/README.md) for what it does and how to
install it.

```
Distribution:
Plasma / KWin / Qt:        (plasmashell --version, kwin_wayland --version, qtpaths6 --qt-version)
Session:                   Wayland / X11
Native module installed:   yes / no
Kopypast commit:
```

Seed snippets:

- `Plain` with text `plain text`
- `Unicode` with text `čćž 日本語 😀 ≠ 0.3̅`
- `Multiline` with three lines, the first indented by four spaces and a
  trailing tab on the second
- `Variables` with text `Today is {DATE} in {YEAR}`
- `Fields` with text `Hello {{NAME}}` (a named field)

Before each drag, copy `clipboard marker` from Kate. Afterwards paste
somewhere to check that the clipboard still holds it.

| # | Steps | Expected | Result |
| --- | --- | --- | --- |
| 1 | Drag each of Plain, Unicode and Multiline into Kate, then into Konsole | Exact text in both, including indentation, tab and line breaks; clipboard unchanged | |
| 2 | Drag Variables into Kate | Date and year resolved at the moment of the drag | |
| 3 | Try to drag Fields | Not draggable; clicking it opens the field dialog, and Copy puts the filled text on the clipboard | |
| 4 | Start a drag and press Esc, or drop on the panel | Nothing inserted; the use count (sort by recent use) does not change; with the pointer back in the popup, it does not close later | |
| 5 | Unpinned, "close when focus is lost" on: click Kate | Popup closes | |
| 6 | Same with the setting off, and with focus follows mouse | Popup stays open if the pointer comes back within about 1.5 s, and closes once it stays on Kate | |
| 7 | Pinned: click Kate | Popup stays open | |
| 8 | Close after copy set to immediate: click a snippet | Copied, popup closes at once | |
| 9 | Close after copy delayed (1.5 s): click a snippet, then start dragging another before the popup closes | The popup stays open during the drag; after an accepted drop it closes; the drop counts one use | |
| 10 | Close after copy delayed: click a snippet, then start dragging another and press Esc | With the pointer back in the popup, it stays open and does not close later | |
| 11 | Keyboard: open the popup with its shortcut, type to search, use the arrow keys, press Enter | The selected snippet is copied; Escape closes the popup | |
| 12 | Keyboard: select Fields and press Enter | Field dialog opens with focus in the first field; Enter copies | |
| 13 | Repeat 1 and 4 without the native module | Same results | |

Note any difference between Wayland and X11, and between the two receivers.
