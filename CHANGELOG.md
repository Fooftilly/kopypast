# Changelog

## Unreleased

- `install.sh` installs, updates and removes Kopypast from a checkout. It asks what to install and how (for you only, for all users or as the Arch package, with or without the native module and global shortcut), handles a per-user copy shadowing a system one and copies installed by hand blocking the Arch package, and never touches your snippets or settings. See [packaging/README.md](packaging/README.md#the-install-script).

### Fixes

- Template fields can have slashes in their names, such as `{{OWNER/REPOSITORY}}`. They were copied as is instead of asking for a value.

## 2.1.0

- A global shortcut copies the last used snippet again without opening the popup. Set it in **General → Shortcuts** or in System Settings. Snippets with fields open the popup to fill them in. Needs the native module built with `kglobalaccel`.
- Optional automatic backup history: with the native module, Kopypast can save a snapshot before you change snippets, at most every 10 minutes, and restore it from **Snippets → History**. Off by default.
- CI now also tests Debian 13 (Plasma 6.3, Qt 6.8) on X11 and Wayland, and builds the native module against Qt 6.5. [docs/compatibility.md](docs/compatibility.md) lists the tested versions.
- CI now tests the widget in a real Plasma panel on X11 and Wayland: opening it from the panel, dragging snippets into another application, refused drops and closing on focus loss. [docs/panel-testing.md](docs/panel-testing.md) also has a checklist for a real desktop session.
- With **Close when another window gets focus** turned off, the popup now closes once it has lost focus and the pointer has stayed outside it for 1.5 seconds. Moving back in sooner, an open dialog or menu, a snippet drag or pinning keeps it open. This covers focus follows mouse, where a click into another window could not close the popup.
- Typing in the search field stays fast with long snippets. Previews now highlight and lay out only the text that fits in the row; search and copying still use the whole snippet.

### Fixes

- The template fields dialog shows its fields and preview with the Plasma desktop style, instead of leaving them outside the dialog. Pressing Enter in a field copies, like OK.
- Dragging to reorder snippets in **Settings → Snippets** no longer makes rows collapse and jump.
- The History dialog and General settings link to the native module instructions.
- The native module now builds without the CMake warning about Qt policy QTP0001.

### Development

- An advisory qmllint check for the widget and test QML (`tests/qmllint/run_qmllint.py`).
- The native module tests also run with AddressSanitizer and UndefinedBehaviorSanitizer (`native/run-sanitizers.sh`).
- Clazy static analysis for the native module (`native/run-clazy.sh`). The clipboard test helper window now has its `Q_OBJECT` macro.

## 2.0.0

First release of the maintained fork. It installs as a separate widget, `io.github.fooftilly.kopypast`, next to the original Kopypast 1.0.6. To bring your snippets over, use **Snippets → Backup** in the original widget and **Snippets → Restore** in this one.

### Shared snippet libraries

- Several widgets, for example one panel widget per screen, can share one snippet library. Open **Configure Kopypast → Snippets → Share…** to create a library from your snippets or join an existing one. Each widget keeps its own snippets and gets them back when you stop sharing.
- Widgets that share a library update when another widget changes it.
- You can edit, back up and restore the selected shared library from the settings page.
- Shared libraries need the optional native module (see the README).

### Organizing and finding snippets

- Favorites, categories and tags, with bulk rename and remove for categories and tags.
- Filter the popup by category or tag.
- Search matches several words in any order and highlights matches in previews. It ignores case, accents and equivalent Unicode spellings, so `casa` finds `Čaša` and `lodz` finds `Łódź`. Marks that change meaning, such as in `≠` or `0.3̅`, still count.
- Optional typo-tolerant search.
- Sort by recent use, creation date or name.

### Templates

- Snippets can contain placeholders that ask for values when you copy them.
- Preview resolved template variables before copying.

### Popup

- Add, edit and remove snippets directly from the popup.
- Drag a snippet from the popup into another application.
- New setting: keep the popup open when another window gets focus, or close it.
- Keyboard-first activation, so you can open the popup with a shortcut and pick a snippet without the mouse.
- Copy uses the public Qt clipboard API when the native module is installed.

### Backup and restore

- New versioned backup format that keeps distinct snippets on restore.
- Direct JSON file import and export with the optional native module. Saving over an existing file asks for confirmation.

### Fixes

- Your snippet draft stays open when a save is rejected or the snippet changed elsewhere, instead of being lost.
- Snippets that are too large for KConfig are rejected instead of being silently truncated.
- Invalid stored snippet configuration no longer breaks the widget.
- Popup selection, copy behavior and close timers work reliably.
- The snippet editor stays inside the popup, the selected snippet is readable, and settings rows fit their text.
- The Share Snippets dialog lays out correctly.
- About credits the original author, Vladimir Kosolapov, and the fork maintainer.

### Known limitations

- The library is still limited to 100 snippets (#32).
- Without the native module, copying falls back to a private Kirigami clipboard helper (#20).
