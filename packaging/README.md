# Packaging Kopypast

Kopypast has two parts:

- **The widget** (`package/`): QML only. It works on its own and is installed per user with `kpackagetool6`, without root.
- **The optional native module** (`native/`, QML import `io.github.fooftilly.kopypast.fileio 1.0`): file backup and restore, shared libraries, automatic backup history and the public Qt clipboard. It is a compiled Qt plugin, so it must be built for the Qt version on the system.

The widget loads the module at runtime and keeps working without it. A module that is missing, or too old to provide a type the widget asks for, is treated as absent for that feature. Qt refuses to load a plugin built against a newer Qt than the one running, and the widget then also runs without it. `ModuleInfo.version` reports which Kopypast release built the module, and `ModuleInfo.builtWithQt` the Qt version it was built against.

Always install the widget and the module from the same release. The CMake project version in `native/CMakeLists.txt` and `Version` in `package/metadata.json` must match; CI checks this.

## The install script

[`install.sh`](../install.sh) at the top of the repository runs the steps below for you. `./install.sh status` shows every copy that is installed, and `./install.sh` without arguments asks what to do. The options map to the paths in this document:

| Option | What it does |
|---|---|
| `--widget user` (default) | `kpackagetool6 --install`, or `--upgrade` when already installed |
| `--widget system` | Copies `package/` to `/usr/share/plasma/plasmoids/io.github.fooftilly.kopypast` (sudo) |
| `--module user` | Builds into `build/install-user`, installs into `~/.local/lib/qt6/qml` and writes `~/.config/plasma-workspace/env/kopypast-qml.sh`, unless that file already has other content |
| `--module system` | Builds into `build/install-system` and installs into the directory `qtpaths6 --query QT_INSTALL_QML` reports (sudo) |
| `--widget none`, `--module none` | Leaves that part out |
| `--arch` | Builds the Arch package from `packaging/arch/PKGBUILD` in `build/arch/release`, then installs it with `pacman -U`; add `--from-checkout` to package the current commit instead of the release, in `build/arch/checkout` |
| `--shortcut auto\|on\|off` | Passed to `KOPYPAST_GLOBAL_SHORTCUT`; not accepted with `--arch`, because the package always includes the shortcut |
| `--tests` | Builds and runs the module's tests before installing |

`--module` defaults to the scope of `--widget`, so `--widget none` alone installs only the module, for your user. Run the script as your normal user; it uses sudo only for the system-wide steps, and refuses to run per-user steps as root.

It handles the conflicts described below. Before installing the Arch package it offers to remove a per-user widget or module, which would take precedence over the package, and it must remove a widget or module installed by hand under `/usr`, because pacman refuses to overwrite those files. It keeps them until the package is installed: copies under `/usr` are only moved aside while pacman runs and come back if it fails or you decline, and per-user copies are removed afterwards. A failed download, build, test or `pacman -U` therefore leaves them working. While the package is installed it refuses system-wide installs by hand, and it warns when a per-user copy shadows a system one.

`./install.sh uninstall` removes every copy it finds, the Arch package with `pacman -R`; `--widget` and `--module` (`user`, `system` or `all`) and `--arch` limit it. It removes the module directory `io/github/fooftilly/kopypast/fileio` itself, so it needs no build directory, and never removes files pacman owns. It replaces or removes `kopypast-qml.sh` only when the file holds nothing but the Kopypast line, as written by the script or by the manual steps below; a file with other content is left as it is. Snippets, settings, shared libraries and backup history are never touched. Add `--dry-run` to see the commands first, `--yes` to skip the questions and `--restart-plasma` to restart Plasma Shell when done. Plasma reads `~/.config/plasma-workspace/env/` only at login, so after a first per-user module install a plain restart of Plasma Shell does not find the module; `--restart-plasma` then adds the module path to the running session's `QML_IMPORT_PATH` with `systemctl --user set-environment`, keeping its other paths, and otherwise the script asks you to log out and in.

## Arch Linux

[`arch/PKGBUILD`](arch/PKGBUILD) builds the module from the release tag, runs its tests and installs both parts system-wide:

```sh
cd packaging/arch
makepkg -si
```

The PKGBUILD builds the published 2.1.0 release, with the global shortcut. Each release updates `pkgver` and `sha256sums` after its tag exists, because the checksum is that of the tag's archive.

- Widget: `/usr/share/plasma/plasmoids/io.github.fooftilly.kopypast`
- Module: `/usr/lib/qt6/qml/io/github/fooftilly/kopypast/fileio`

**Updates:** bump `pkgver`, run `updpkgsums` and `makepkg -si` again. Arch rebuilds against new Qt releases through `pkgrel`; if a Qt update leaves the module unloadable, rebuild the package (`makepkg -sif`). **Removal:** `sudo pacman -R plasma6-applets-kopypast`.

A per-user copy installed earlier with `kpackagetool6` takes precedence over the packaged widget. Remove it with `kpackagetool6 -t Plasma/Applet -r io.github.fooftilly.kopypast` to use the package. Neither step touches your snippets or settings: they are stored in `~/.config/plasma-org.kde.plasma.desktop-appletsrc`, shared libraries in `~/.local/share/io.github.fooftilly.kopypast/libraries/` and backup history in `~/.local/share/io.github.fooftilly.kopypast/history/`.

The *Arch package* CI job first runs `makepkg --verifysource` on the unchanged PKGBUILD, which downloads the pinned release archive and checks its checksum. It then builds the PKGBUILD from the checked-out source, which is what the next release will contain, and checks a clean install, an upgrade, module discovery from the system QML path and removal in a throwaway container, and that existing widget data stays unchanged.

## Other distributions

Install the widget with `kpackagetool6` as described in the main README. To build the module you need CMake 3.21 or newer, a C++17 compiler, Ninja (or Make) and the Qt 6.5+ development packages for Core, Gui and Qml:

| Distribution | Packages |
|---|---|
| Debian, Ubuntu | `build-essential cmake ninja-build qt6-base-dev qt6-declarative-dev` |
| Fedora | `gcc-c++ cmake ninja-build qt6-qtbase-devel qt6-qtdeclarative-devel` |
| openSUSE | `gcc-c++ cmake ninja qt6-base-devel qt6-declarative-devel` |

For the [global shortcut](../README.md#copy-the-last-snippet-again), also install the KGlobalAccel development package (`libkf6globalaccel-dev` on Debian and Ubuntu, `kf6-kglobalaccel-devel` on Fedora and openSUSE). CMake builds the shortcut when it finds the library; pass `-DKOPYPAST_GLOBAL_SHORTCUT=ON` to stop with an error instead when it is missing, or `OFF` to leave it out.

Then build and install for the whole system:

```sh
cmake -S native -B build/native -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF \
      -DCMAKE_INSTALL_PREFIX=/usr -DKOPYPAST_QML_INSTALL_DIR=<qml-root>
cmake --build build/native
sudo cmake --install build/native
```

`<qml-root>` is the directory Qt loads QML modules from, relative to the prefix. Ask Qt for it with `qtpaths6 --query QT_INSTALL_QML` (or `qmake6 -query QT_INSTALL_QML`); for example `lib/qt6/qml` on Arch, `lib/x86_64-linux-gnu/qt6/qml` on Debian and Ubuntu, `lib64/qt6/qml` on Fedora and openSUSE.

**Without root**, install into your home folder and tell Plasma where to look:

```sh
cmake -S native -B build/native -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF \
      -DCMAKE_INSTALL_PREFIX="$HOME/.local" -DKOPYPAST_QML_INSTALL_DIR=lib/qt6/qml
cmake --build build/native
cmake --install build/native
mkdir -p ~/.config/plasma-workspace/env
echo 'export QML_IMPORT_PATH="$HOME/.local/lib/qt6/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"' \
    > ~/.config/plasma-workspace/env/kopypast-qml.sh
```

Here `lib/qt6/qml` does not have to match your distribution's Qt layout: Qt does not search your home folder on its own, and the `QML_IMPORT_PATH` line points Plasma at whatever directory you chose. If you pick another directory, use it in both places.

Log out and in again (or restart Plasma Shell) after installing.

**Updates:** check out the new release, upgrade the widget with `kpackagetool6 -t Plasma/Applet --upgrade package`, and rebuild and reinstall the module from the same checkout. Rebuild the module after a Qt minor upgrade (for example 6.8 to 6.9) as well.

**Removal:** `cmake --build build/native --target uninstall` (with `sudo` for a system install) removes exactly the files the last install from that build directory wrote; then remove the widget with `kpackagetool6 -t Plasma/Applet -r io.github.fooftilly.kopypast`. Your snippets and settings stay in place.

Nothing is downloaded or executed at runtime; the module is only what you built.
