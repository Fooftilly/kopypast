# Changelog

## 2.2.0

**Changed default:** Enter now copies the first match. **General → Keyboard navigation** is on by default, also in existing widgets that never changed it: the first match is highlighted as you type, Up and Down move the selection and Enter copies it. The option is now also available for desktop widgets.

Install the widget and the native module from the same release. Listing shared libraries, repairing a damaged one and releasing the shortcut of a removed widget need the updated module.

### Popup and snippet editor

- Add a snippet to your favorites, or remove it, from its menu in the popup.
- Unsaved snippet drafts are kept. A click outside the editor no longer closes it, **Cancel** and Escape ask before discarding changes, and the draft is still there after you close and reopen the popup. It does not survive a Plasma restart.
- With **Show bottom toolbar** off, you can still undo a deletion, add snippets and pin the popup, from a message after deleting and from the snippet menu.
- At the snippet limit, the add button and **Duplicate** explain the limit and open the settings where you can raise it.
- **Available Variables** opens with a click or the keyboard, and also lists named fields and the backslash that copies a variable literally.
- The global shortcut shows a short notification with the title of the snippet it copied.
- Icon-only buttons and text fields have names for screen readers.

### Backup and restore

- The restore dialog stays open and shows the reason when a backup cannot be restored, so you can correct the text and try again.
- When some snippets were edited since the backup, the restore dialog names them and lets you restore the others, or also add the backup's versions as copies.

### Shared snippet libraries

- **Restore** and **History** can repair a shared library whose file is damaged or missing. The damaged file is kept beside the new one, and **Copy damaged data** copies what is still readable. Other widgets that use the library continue on their own once it is repaired.
- The share dialog lists the existing libraries and shows the naming rule from the start. The notice to apply the settings goes away once they are applied.

### Installation

- `install.sh` installs, updates and removes Kopypast from a checkout. It asks what to install and how (for you only, for all users or as the Arch package, with or without the native module and global shortcut), handles a per-user copy shadowing a system one and copies installed by hand blocking the Arch package, and never touches your snippets or settings. See [packaging/README.md](packaging/README.md#the-install-script).

### Fixes

- Saving the settings pages no longer undoes snippets added, edited, deleted or used in the popup while they were open, or a shortcut changed in System Settings. If both sides changed the same thing, the Snippets page warns you.
- Editing a snippet or the default template keeps its no-break spaces and Windows line endings, and so do backups. Backups with Unicode line separators can be restored. No-break spaces that you type or paste into the editor are still saved as normal spaces.
- Template fields can have slashes in their names, such as `{{OWNER/REPOSITORY}}`. They were copied as is instead of asking for a value.
- The global shortcut copies the snippet you used last even if that use could not be saved.
- Removing a widget releases its global shortcut key. Keys left by widgets removed earlier can be deleted in **System Settings → Shortcuts → Kopypast**.
- Turning off **Enable search bar** clears the search, so the popup does not stay filtered.
- Typo-tolerant search keeps words with characters such as `々`, `ª`, `º`, `µ` and the zero-width non-joiner whole.
- Search highlighting no longer splits emoji, keycaps or letters with combining marks.
- The undo button goes away when the deleted snippet is already back.
- A change that is too large for a shared library is refused with a message, without blocking later changes.
- Automatic backups keep running after the clock is set back.

### Development

- The Wayland CI jobs use a Weston version that still has the X11 backend, and retry its download.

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
