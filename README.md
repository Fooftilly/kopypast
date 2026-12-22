<img src="package/contents/icons/io.github.fooftilly.kopypast.svg" width="128" align="left" alt="Kopypast icon"/>

# Kopypast

A KDE Plasma 6 widget for storing, searching and copying text snippets.

Maintained fork of [Vladimir Kosolapov's Kopypast](https://github.com/vmkspv/kopypast).

<img src="preview.png" width="748" alt="Popup widget"/>

## Installation

Requires KDE Plasma 6 and `kpackagetool6`. Plasma 6.3 (Debian 13) and later are tested; see [docs/compatibility.md](docs/compatibility.md) for the versions and what is covered.

```sh
git clone https://github.com/Fooftilly/kopypast.git
cd kopypast
kpackagetool6 -t Plasma/Applet --install package
```

Add Kopypast using the Plasma widget browser.

Or let `install.sh` do it. Run without arguments, it shows what is installed and asks what to install and how: for you only without root, for all users, as the Arch package, the widget with or without the [native module](#optional-file-backups), with or without the global shortcut. It updates and removes the same way, and never touches your snippets or settings:

```sh
./install.sh                          # choose interactively
./install.sh install                  # widget and native module, for you only
./install.sh install --widget system  # both for all users (asks for sudo)
./install.sh install --arch           # the Arch package, via pacman
./install.sh uninstall                # remove every copy found
./install.sh --help                   # all options
```

To migrate from the original widget, use **Snippets → Backup** there, then **Snippets → Restore** in this fork. Both widgets can coexist. For subsequent updates to this fork, use `--upgrade`.

## Optional file backups

Clipboard backup and restore work without extra installation. To enable direct JSON file import/export, shared snippet libraries, automatic backup history and copying through the public Qt clipboard API, install the optional native Qt module. On Arch Linux, the [PKGBUILD](packaging/arch/PKGBUILD) installs the widget and the module together:

```sh
cd packaging/arch
makepkg -si
```

It builds the published 2.1.0 release, including the global shortcut.

To build only the module on Arch, install `base-devel`, `cmake`, `ninja`, `qt6-declarative` and `kglobalaccel` first (`kglobalaccel` is only needed for the [global shortcut](#copy-the-last-snippet-again)):

```sh
cmake -S native -B build/native -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF
cmake --build build/native
sudo cmake --install build/native --prefix /usr
```

The default module destination on Arch is `/usr/lib/qt6/qml/io/github/fooftilly/kopypast/fileio`. [packaging/README.md](packaging/README.md) covers other distributions, installing without root, updates and removal (`cmake --build build/native --target uninstall`). Install the widget and the module from the same release, and rebuild the module after Qt minor upgrades. Restart Plasma Shell after installing the module.

Open **Configure Kopypast → Snippets → Backup/Restore** to use the file buttons. Restore loads the file into the existing preview/input and applies the same validation only after you accept. Save requires explicit confirmation to replace an existing file. Files are limited to 16 MiB. Backups contain plaintext; keep them private.

## Shared snippet libraries

With the optional native module installed (see above), several Kopypast widgets can use one snippet library, for example a panel widget on each screen. Open **Configure Kopypast → Snippets → Share…**, enter a library name (lowercase letters, digits, `-` or `_`) or choose an existing library from the list, and either **Create from these snippets** or **Join existing**, then apply the settings. Each widget keeps its own snippets unchanged; they return when you choose **Stop sharing**.

Add, edit and delete shared snippets from the popup, or from **Configure Kopypast → Snippets**, which shows the shared library while one is selected. Changes to a shared library are saved immediately, not on Apply, and appear in the other widgets automatically. Apply only saves the choice of library. If two widgets save at the same time, the later save is refused instead of overwriting the other change; use **Refresh** in the popup and try again. If the module is missing or the library file is unreadable, the popup explains the problem and blocks changes rather than saving to the widget's own snippets.

To repair a missing or damaged library, open **Configure Kopypast → Snippets** and use **Restore** with a backup or **History** with a snapshot. Both write the library again. **Copy damaged data** copies what is still readable, and the damaged file is kept in the same folder as `<name>.damaged-<date>.json`. Other widgets that use the library continue by themselves.

Libraries are stored as versioned backup files in `~/.local/share/io.github.fooftilly.kopypast/libraries/`. They contain plaintext; keep them private.

## Copy the last snippet again

With the optional native module built with KDE's `kglobalaccel` (the Arch package does this), **Configure Kopypast → General → Shortcuts → Copy the last used snippet again** sets a system-wide key that copies the snippet you copied or dragged most recently, without opening the popup. A short notification says which snippet was copied. It has no key by default. A snippet with fields opens the popup and asks for them first. If nothing was copied yet, the key opens the popup. The key also appears in **System Settings → Shortcuts** under Kopypast, and a change in either place shows in the other. Each widget has its own key, which is free again once you remove the widget. With a shared library, the last snippet any of its widgets used counts.

## Automatic backup history

With the optional native module, **Configure Kopypast → General → Keep automatic backup history** saves a snapshot of your snippets before you change them, at most once every 10 minutes. It is off by default. Copying a snippet only updates usage statistics and saves nothing. Each widget's own snippets and each shared library keep a separate history in `~/.local/share/io.github.fooftilly.kopypast/history/`, readable only by you and stored as plaintext versioned backup files.

Up to 20 snapshots, 30 days and 5 MiB are kept per library, and the newest snapshot is always kept. Open **Snippets → History** to restore a snapshot, which replaces the current snippets after you confirm and first saves them to the history, or to delete the history. Snapshots never leave your computer and are never rewritten; invalid snippet data is never saved over them.

## Keyboard shortcuts

For a panel instance, right-click Kopypast, open **Configure Kopypast → Keyboard Shortcuts**, and assign a shortcut. Plasma registers the shortcut for that widget instance and handles conflicts. No default key combination is reserved.

The shortcut toggles the popup. With the search bar enabled, opening the popup focuses search when snippets are available. Select results with Up/Down and copy with Enter; the first match is selected as you type. Turn off **General → Keyboard navigation** if you do not want this. The panel icon can also be focused with Tab and activated with Space or Enter.

If several instances are installed, assign a different shortcut to each instance. Test from another application to confirm that Plasma grants focus to the popup.

A panel popup closes when another window gets focus. If that happens too easily, for example with focus following the mouse, turn off **General → Close when another window gets focus**. The popup then stays open while you use it. With focus following the mouse, a click into another window cannot be seen by the widget, so instead the popup closes once the pointer has been outside it for about 1.5 seconds while another window has focus. An open dialog, menu or drag keeps it open. It also closes when you copy a snippet, press Escape or use its shortcut. The popup and the snippet editor stay open while the editor has unsaved text, and closing the editor asks before discarding it. The pin button keeps it open even after copying.

## Drag and drop

Drag a snippet from the popup into another application to drop its text there, for example into an editor or a terminal. Dropping does not depend on which window has focus. Date/time variables are filled in when the drag starts. Snippets with named fields such as `{{PROJECT}}` need the fields dialog, so click those to copy them instead.

## Search

Search matches every word you type, in any order, against snippet titles, text, categories and tags. Case, accents and equivalent Unicode spellings are ignored, so `casa` finds `Čaša` and `lodz` finds `Łódź`. Results keep the selected sort order, with favorites first.

Enable **General → Tolerate typos in search** to also show snippets where a word of four or more letters differs by one letter, a missing or extra letter, or two swapped letters, including while you are still typing a longer word. These approximate matches appear after all exact matches and are not highlighted.

## Template fields

Use `{ISO_DATE}` or other built-in date/time variables to insert the current value. Use a named field such as `{{PROJECT}}`, `{{PR_NUMBER}}` or `{{OWNER/REPOSITORY}}` to ask for text before copying. Each distinct uppercase field appears once, even if used several times in a snippet. The preview uses one date/time snapshot; the copied text is the accepted preview. Values are not saved in the snippet. Cancel to leave the clipboard unchanged.

A field name starts with an uppercase letter A–Z, followed by uppercase letters, digits or underscores. It can have several such parts separated by single slashes, as in `{{OWNER/REPOSITORY}}`. Spaces, lowercase letters and other punctuation are not allowed; text in double braces that does not follow these rules is copied unchanged.

Prefix a recognized variable or field with a backslash (for example, `\{{PROJECT}}`) to copy it literally. Disable variable handling in General settings to copy templates unchanged.

## Contributing

Pull requests are welcome. See the [translation guide](translate/README.md) and [KDE Community Code of Conduct](https://kde.org/code-of-conduct).

To lint the QML, install `qt6-declarative`, `kirigami`, `libplasma`, `kcmutils` and `plasma-workspace` (they provide the KDE QML type information), build the native module as above, and run:

```sh
python3 tests/qmllint/run_qmllint.py --native-qml build/native/qml
```

It first checks that qmllint reports the known-bad `tests/qmllint/fixtures/invalid_binding.qml`, then lints the widget, the tests and the integration tests. The shipped QML loads the native module only through `Qt.createQmlObject`, so it is linted as if the module were absent. The native integration tests import it and are linted against the built module's type information; without `--native-qml` they are skipped. Every diagnostic is printed as `file:line:column`. Only the gated categories listed in the script (types, imports, properties and bindings) fail the run, with exit status 1; exit status 2 means the lint itself could not run. A false positive is silenced only on its own line with `// qmllint disable <category>` and a comment that explains it; two integration tests that reach into `Loader` and `createObject()` results disable `missing-property` for the whole file. The CI job is advisory. An advisory category moves to the gate once it has no false positives in CI and its existing findings are fixed. The remaining advisory findings are mostly `unqualified`, because Plasma provides `i18n()` and `plasmoid` as context properties that qmllint cannot see.

To check the native module for memory errors and undefined behavior, run `bash native/run-sanitizers.sh` (on Arch, also install `kirigami` to include the backup dialog test). It builds the module and its tests with AddressSanitizer and UndefinedBehaviorSanitizer (`-DKOPYPAST_SANITIZE=ON`) in `build/native-sanitize`, runs CTest, then runs the QML integration tests against the instrumented module. Any report fails the run. Three known-bad programs in `native/sanitizer-fixtures` prove that the build is instrumented: their tests pass only when the sanitizer reports the defect. `qmltestrunner` itself is not instrumented, so the script preloads the sanitizer runtimes for it, and only code in the module is checked there. The X11/Wayland clipboard peer check is not run under sanitizers. The script supports GCC only: with another compiler it stops with exit status 2 before building. Never install a sanitizer build.

To check the native module with [Clazy](https://github.com/KDE/clazy), install `clang` and `clazy` (on Arch, next to the packages above) and run `bash native/run-clazy.sh`. It builds the module with Clang in `build/native-clazy`, first checks that Clazy reports the known-bad code in `native/clazy-fixtures`, then analyses every C++ file in `native/` with levels 0 to 2 plus selected manual checks. Generated and Qt headers are skipped. It exits 1 when there are findings and 2 when the analysis could not run. A finding that is not a defect is excluded on its own line with a `// clazy:exclude=<check>` comment that says why. The CI job is advisory; a check becomes a required gate once it has stayed free of false positives for a few releases.

## License

[GPL-3.0](COPYING).
