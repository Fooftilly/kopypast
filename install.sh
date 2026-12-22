#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Installs, updates, removes and builds Kopypast from this checkout.
#
#   ./install.sh                 ask what to install and how
#   ./install.sh install [opts]  install or update
#   ./install.sh uninstall [opts]
#   ./install.sh build [opts]    build the native module only
#   ./install.sh status          show what is installed where
#
# Run it as your normal user; it asks for sudo only for system-wide steps.
# It never touches your snippets, settings, shared libraries or backup
# history (~/.config/plasma-org.kde.plasma.desktop-appletsrc and
# ~/.local/share/io.github.fooftilly.kopypast/).

set -euo pipefail

readonly ID=io.github.fooftilly.kopypast
readonly PKGNAME=plasma6-applets-kopypast
readonly MODULE_SUBDIR=io/github/fooftilly/kopypast/fileio
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
readonly SRC

DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
CONFIG_HOME=${XDG_CONFIG_HOME:-$HOME/.config}
# Containers and some services do not set USER.
USER_NAME=${USER:-$(id -un)}
readonly USER_WIDGET_DIR=$DATA_HOME/plasma/plasmoids/$ID
readonly SYSTEM_WIDGET_DIR=/usr/share/plasma/plasmoids/$ID
readonly USER_QML_ROOT=$HOME/.local/lib/qt6/qml
readonly ENV_FILE=$CONFIG_HOME/plasma-workspace/env/kopypast-qml.sh
readonly ENV_MARKER='# Written by Kopypast install.sh; removed by ./install.sh uninstall.'
# shellcheck disable=SC2016 # expanded by Plasma at login, not here
readonly ENV_LINE='export QML_IMPORT_PATH="$HOME/.local/lib/qt6/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"'

# Options and their defaults.
WIDGET=        # user | system | none (uninstall also: all)
MODULE=        # user | system | none (uninstall also: all)
ARCH=0         # 1: use the Arch package instead
ARCH_SOURCE=release   # release | checkout
SHORTCUT=AUTO  # AUTO | ON | OFF
SHORTCUT_GIVEN=0
BUILD_DIR=
RUN_TESTS=0
ASSUME_YES=0
DRY_RUN=0
RESTART=0

if [[ -t 1 ]]; then
    bold=$'\e[1m' red=$'\e[31m' yellow=$'\e[33m' green=$'\e[32m' reset=$'\e[0m'
else
    bold='' red='' yellow='' green='' reset=''
fi
info() { printf '%s==>%s %s\n' "$green$bold" "$reset" "$*"; }
warn() { printf '%swarning:%s %s\n' "$yellow$bold" "$reset" "$*" >&2; }
die() { printf '%serror:%s %s\n' "$red$bold" "$reset" "$*" >&2; exit 1; }

usage() {
    cat <<EOF
Usage: ./install.sh [command] [options]

Commands:
  install      Install or update Kopypast (default when options are given)
  uninstall    Remove Kopypast. Your snippets and settings are kept.
  build        Build the native module without installing it
  status       Show what is installed where
  help         Show this help

Run without a command or options in a terminal to choose interactively.

Install options:
  --widget user|system|none   Install the widget for your user (default,
                              no root) or for all users, or not at all.
  --module user|system|none   Install the optional native module into your
                              home folder (no root), for the whole system,
                              or not at all. Default: same as --widget, or
                              user with --widget none (installs the module only).
  --arch                      Build and install the Arch Linux package
                              (widget and module, system-wide, via pacman).
  --from-checkout             With --arch: package this checkout instead of
                              the published release in the PKGBUILD.
  --shortcut auto|on|off      Build the global shortcut (needs KGlobalAccel).
                              auto builds it when the library is found.
                              Not with --arch: the package always has it.
  --tests                     Build and run the module's tests first
                              (the Arch package always runs them).
  --build-dir DIR             Build directory (default: build/install-<scope>)
  --restart-plasma            Restart Plasma Shell when done.

Uninstall options:
  --widget user|system|all|none
  --module user|system|all|none
  --arch                      Remove the Arch package.
                              Without options, everything found is removed.

Common options:
  -y, --yes                   Do not ask for confirmation.
  -n, --dry-run               Print the commands without running them.
  -h, --help                  Show this help.

Examples:
  ./install.sh install                         widget and module, for you only
  ./install.sh install --widget system         both system-wide (uses sudo)
  ./install.sh install --module none           widget only
  ./install.sh install --arch                  Arch package of the release
  ./install.sh uninstall                       remove every copy found
EOF
}

# --- helpers -----------------------------------------------------------------

quote() { local out='' a; for a in "$@"; do out+=" $(printf '%q' "$a")"; done; printf '%s' "${out# }"; }

run() {
    printf '  %s$ %s%s\n' "$bold" "$(quote "$@")" "$reset"
    ((DRY_RUN)) || "$@"
}

as_root() {
    if ((EUID == 0)); then
        run "$@"
    else
        have sudo || die "sudo is needed for system-wide steps"
        run sudo "$@"
    fi
}

have() { command -v "$1" >/dev/null 2>&1; }

confirm() {
    ((ASSUME_YES)) && return 0
    [[ -t 0 ]] || die "not a terminal: pass --yes to confirm"
    local answer
    read -r -p "$1 [Y/n] " answer
    [[ -z $answer || $answer == [yY]* ]]
}

# choose "question" default option...  -> prints the chosen option
choose() {
    local question=$1 default=$2 answer i
    shift 2
    local -a options=("$@")
    {
        printf '\n%s%s%s\n' "$bold" "$question" "$reset"
        for i in "${!options[@]}"; do
            printf '  %d) %s\n' "$((i + 1))" "${options[i]#*|}"
        done
    } >&2
    while true; do
        read -r -p "Choice [$default]: " answer
        answer=${answer:-$default}
        if [[ $answer =~ ^[0-9]+$ ]] && ((answer >= 1 && answer <= ${#options[@]})); then
            printf '%s' "${options[answer - 1]%%|*}"
            return
        fi
        printf 'Enter a number from 1 to %d.\n' "${#options[@]}" >&2
    done
}

source_version() {
    sed -n 's/^ *"Version": "\(.*\)",$/\1/p' "$SRC/package/metadata.json"
}

installed_version() { # dir
    [[ -f $1/metadata.json ]] && sed -n 's/^ *"Version": "\(.*\)",$/\1/p' "$1/metadata.json"
}

# Absolute directory Qt loads system QML modules from.
system_qml_root() {
    local q
    for q in qtpaths6 /usr/lib/qt6/bin/qtpaths /usr/lib64/qt6/bin/qtpaths; do
        if have "$q"; then
            "$q" --query QT_INSTALL_QML 2>/dev/null && return
        fi
    done
    for q in qmake6 /usr/lib/qt6/bin/qmake /usr/lib64/qt6/bin/qmake; do
        if have "$q"; then
            "$q" -query QT_INSTALL_QML 2>/dev/null && return
        fi
    done
    for q in /usr/lib/qt6/qml /usr/lib/x86_64-linux-gnu/qt6/qml /usr/lib/aarch64-linux-gnu/qt6/qml /usr/lib64/qt6/qml; do
        [[ -d $q ]] && { printf '%s\n' "$q"; return; }
    done
    return 1
}

SYSTEM_QML_ROOT=$(system_qml_root || true)
readonly SYSTEM_QML_ROOT
system_module_dir() { [[ -n $SYSTEM_QML_ROOT ]] && printf '%s/%s' "$SYSTEM_QML_ROOT" "$MODULE_SUBDIR"; }

arch_installed() { have pacman && pacman -Q "$PKGNAME" >/dev/null 2>&1; }

# True when pacman owns the path (so it must not be removed by hand).
pacman_owned() { have pacman && pacman -Qqo "$1" >/dev/null 2>&1; }

user_widget_installed() { [[ -f $USER_WIDGET_DIR/metadata.json ]]; }
system_widget_installed() { [[ -f $SYSTEM_WIDGET_DIR/metadata.json ]]; }
user_module_installed() { [[ -f $USER_QML_ROOT/$MODULE_SUBDIR/qmldir ]]; }
system_module_installed() { local d; d=$(system_module_dir) && [[ -f $d/qmldir ]]; }

need_user() {
    ((EUID != 0)) || die "run this as your normal user, not as root: per-user steps would land in root's home. The script asks for sudo itself."
}

# Removes the empty parent directories of a module up to (not including) root.
prune_empty_parents() { # root dir [runner]
    local root=$1 dir=$2 runner=${3:-run}
    dir=$(dirname "$dir")
    while [[ $dir == "$root"/* && -d $dir && -z $(ls -A "$dir") ]]; do
        $runner rmdir "$dir"
        dir=$(dirname "$dir")
    done
}

# --- status ------------------------------------------------------------------

cmd_status() {
    local v d
    printf '%sKopypast in this checkout:%s %s\n\n' "$bold" "$reset" "$(source_version)"
    if arch_installed; then
        printf 'Arch package:     %s\n' "$(pacman -Q "$PKGNAME")"
    else
        printf 'Arch package:     not installed\n'
    fi
    if user_widget_installed; then
        v=$(installed_version "$USER_WIDGET_DIR")
        printf 'Widget, user:     %s (%s)\n' "${v:-unknown version}" "$USER_WIDGET_DIR"
    else
        printf 'Widget, user:     not installed\n'
    fi
    if system_widget_installed; then
        v=$(installed_version "$SYSTEM_WIDGET_DIR")
        d=''
        pacman_owned "$SYSTEM_WIDGET_DIR/metadata.json" && d=', from the Arch package'
        printf 'Widget, system:   %s (%s%s)\n' "${v:-unknown version}" "$SYSTEM_WIDGET_DIR" "$d"
    else
        printf 'Widget, system:   not installed\n'
    fi
    if user_module_installed; then
        printf 'Module, user:     %s\n' "$USER_QML_ROOT/$MODULE_SUBDIR"
        [[ -f $ENV_FILE ]] || warn "the user module is installed but $ENV_FILE is missing, so Plasma will not find it"
    else
        printf 'Module, user:     not installed\n'
    fi
    if system_module_installed; then
        d=''
        pacman_owned "$(system_module_dir)/qmldir" && d=' (from the Arch package)'
        printf 'Module, system:   %s%s\n' "$(system_module_dir)" "$d"
    elif [[ -z $SYSTEM_QML_ROOT ]]; then
        printf 'Module, system:   unknown (Qt 6 QML directory not found)\n'
    else
        printf 'Module, system:   not installed\n'
    fi
    if user_widget_installed && system_widget_installed; then
        echo
        warn "the per-user widget takes precedence over the system one."
    fi
    if user_module_installed && system_module_installed && [[ -f $ENV_FILE ]]; then
        warn "the per-user module takes precedence over the system one."
    fi
}

# --- build -------------------------------------------------------------------

check_build_tools() {
    have cmake || die "cmake is not installed. See packaging/README.md for the packages your distribution needs."
    have c++ || have g++ || have clang++ || die "no C++ compiler found. See packaging/README.md for the packages your distribution needs."
}

# build_module scope -> configures and builds; sets BUILT_DIR
build_module() {
    local scope=$1 dir prefix qmldir
    local -a generator=()
    check_build_tools
    have ninja && generator=(-G Ninja)
    dir=${BUILD_DIR:-$SRC/build/install-$scope}
    case $scope in
        user)
            prefix=$HOME/.local
            qmldir=lib/qt6/qml
            ;;
        system)
            [[ -n $SYSTEM_QML_ROOT ]] || die "cannot find the Qt 6 QML directory. Install the Qt 6 development packages (qtpaths6)."
            prefix=/usr
            qmldir=$SYSTEM_QML_ROOT
            [[ $qmldir == /usr/* ]] && qmldir=${qmldir#/usr/}
            ;;
        *) die "internal: bad scope $scope" ;;
    esac
    # Reuse an existing build directory with whatever generator made it.
    if [[ -f $dir/CMakeCache.txt ]]; then
        generator=()
    elif [[ -e $dir && -n $(ls -A "$dir") ]]; then
        die "$dir exists and is not a CMake build directory; choose another with --build-dir"
    fi
    info "Building the native module (${scope} install, global shortcut: ${SHORTCUT,,})"
    run cmake -S "$SRC/native" -B "$dir" "${generator[@]}" \
        -DCMAKE_BUILD_TYPE=Release \
        -DBUILD_TESTING="$( ((RUN_TESTS)) && echo ON || echo OFF)" \
        -DCMAKE_INSTALL_PREFIX="$prefix" \
        -DKOPYPAST_QML_INSTALL_DIR="$qmldir" \
        -DKOPYPAST_GLOBAL_SHORTCUT="$SHORTCUT"
    run cmake --build "$dir"
    if ((RUN_TESTS)); then
        info "Running the module's tests"
        run ctest --test-dir "$dir" --output-on-failure
    fi
    BUILT_DIR=$dir
}

cmd_build() {
    need_user
    build_module "${MODULE:-user}"
    info "Built in $BUILT_DIR"
}

# --- install -----------------------------------------------------------------

install_widget_user() {
    need_user
    have kpackagetool6 || die "kpackagetool6 is not installed (it comes with Plasma 6)"
    if user_widget_installed; then
        info "Updating the widget for $USER_NAME ($(installed_version "$USER_WIDGET_DIR") -> $(source_version))"
        run kpackagetool6 -t Plasma/Applet --upgrade "$SRC/package"
    else
        info "Installing the widget for $USER_NAME"
        run kpackagetool6 -t Plasma/Applet --install "$SRC/package"
    fi
}

install_widget_system() {
    if system_widget_installed && pacman_owned "$SYSTEM_WIDGET_DIR/metadata.json"; then
        die "the system widget belongs to the Arch package. Update it with --arch, or remove the package first."
    fi
    info "Installing the widget for all users in $SYSTEM_WIDGET_DIR"
    # Replace the whole directory so files removed in this release go too.
    as_root rm -rf "$SYSTEM_WIDGET_DIR"
    as_root install -d -m 755 "$SYSTEM_WIDGET_DIR"
    as_root cp -r --no-preserve=ownership,mode "$SRC/package/." "$SYSTEM_WIDGET_DIR/"
    as_root find "$SYSTEM_WIDGET_DIR" -type d -exec chmod 755 {} + -o -type f -exec chmod 644 {} +
}

install_module_user() {
    need_user
    build_module user
    info "Installing the native module into $USER_QML_ROOT"
    # Remove the previous copy so a file dropped in this release goes too.
    [[ -d $USER_QML_ROOT/$MODULE_SUBDIR ]] && run rm -rf "$USER_QML_ROOT/$MODULE_SUBDIR"
    run cmake --install "$BUILT_DIR"
    if [[ -e $ENV_FILE ]] && ! env_file_ours; then
        # Someone else's file: never rewrite it.
        if grep -qF "$ENV_LINE" "$ENV_FILE"; then
            info "$ENV_FILE already points Plasma at $USER_QML_ROOT; leaving it as it is"
        else
            warn "$ENV_FILE has other content, so it is left unchanged. Add this line to it for Plasma to find the module:"
            printf '    %s\n' "$ENV_LINE" >&2
        fi
        return
    fi
    info "Pointing Plasma at it with $ENV_FILE"
    run mkdir -p "$(dirname "$ENV_FILE")"
    if ((DRY_RUN)); then
        printf '  %s$ (write %s)%s\n' "$bold" "$ENV_FILE" "$reset"
    else
        printf '%s\n%s\n' "$ENV_MARKER" "$ENV_LINE" >"$ENV_FILE"
    fi
}

# True when the env file holds only what this script, or the manual steps
# in packaging/README.md, wrote into it, so it is safe to replace or remove.
env_file_ours() {
    [[ -f $ENV_FILE ]] || return 1
    local content
    content=$(<"$ENV_FILE")
    [[ $content == "$ENV_MARKER"$'\n'"$ENV_LINE" || $content == "$ENV_LINE" ]]
}

install_module_system() {
    local dir
    dir=$(system_module_dir) || die "cannot find the Qt 6 QML directory"
    if system_module_installed && pacman_owned "$dir/qmldir"; then
        die "the system module belongs to the Arch package. Update it with --arch, or remove the package first."
    fi
    build_module system
    info "Installing the native module into $dir"
    [[ -d $dir ]] && as_root rm -rf "$dir"
    # cmake creates missing directories with the umask, which must not keep
    # other users from reading the module.
    # shellcheck disable=SC2016 # expanded by the inner shell
    as_root sh -c 'umask 022 && exec cmake --install "$1"' sh "$BUILT_DIR"
}

# System directories moved aside while pacman runs. The hidden backup sits next
# to the original, so moving it is a rename on the same file system.
ASIDE=()
aside_path() { printf '%s/.%s.kopypast-backup' "$(dirname "$1")" "$(basename "$1")"; }

move_aside() { # dir...
    local dir backup
    for dir in "$@"; do
        backup=$(aside_path "$dir")
        info "Moving $dir aside"
        # Left by a run that was killed; the copy in use is the current one.
        [[ -e $backup ]] && as_root rm -rf "$backup"
        ASIDE+=("$dir")
        as_root mv -T "$dir" "$backup"
    done
}

discard_aside() {
    local dir
    for dir in "${ASIDE[@]}"; do
        as_root rm -rf "$(aside_path "$dir")"
    done
    ASIDE=()
}

# Puts the copies back unless pacman did install the package.
restore_aside() {
    local dir backup
    if arch_installed; then
        discard_aside
        return
    fi
    for dir in "${ASIDE[@]}"; do
        backup=$(aside_path "$dir")
        [[ -e $backup ]] || continue
        info "Restoring $dir"
        # Anything there now is what a failed pacman run left behind.
        [[ ! -e $dir ]] || as_root rm -rf "$dir" || true
        as_root mv -T "$backup" "$dir" || warn "could not restore $dir; the copy is in $backup"
    done
    ASIDE=()
}

install_arch() {
    need_user
    have makepkg || die "makepkg not found: --arch is for Arch Linux and its derivatives"
    have pacman || die "pacman not found"

    # Conflicts: copies installed by hand would shadow or block the package.
    # Ask now, but keep the working copies until the package is installed, so
    # a failed download, build, test or pacman run leaves them in place. The
    # system copies block pacman, so they are moved aside for its run; the
    # per-user ones only shadow the package and are removed afterwards.
    local -a removals=() blocking=()
    local dir
    if user_widget_installed; then
        warn "a per-user widget ($(installed_version "$USER_WIDGET_DIR")) is installed and would take precedence over the package."
        confirm "Remove the per-user widget after the package is installed? Your snippets and settings are kept." &&
            removals+=(remove_widget_user)
    fi
    if user_module_installed; then
        warn "a per-user module in $USER_QML_ROOT would take precedence over the package."
        confirm "Remove the per-user module after the package is installed?" && removals+=(remove_module_user)
    fi
    if system_widget_installed && ! pacman_owned "$SYSTEM_WIDGET_DIR/metadata.json"; then
        warn "a widget installed by hand in $SYSTEM_WIDGET_DIR blocks the package (pacman refuses to overwrite it)."
        confirm "Replace it with the package?" || die "cannot install the package while $SYSTEM_WIDGET_DIR exists"
        blocking+=("$SYSTEM_WIDGET_DIR")
    fi
    dir=$(system_module_dir || true)
    if [[ -n $dir ]] && system_module_installed && ! pacman_owned "$dir/qmldir"; then
        warn "a module installed by hand in $dir blocks the package (pacman refuses to overwrite it)."
        confirm "Replace it with the package?" || die "cannot install the package while $dir exists"
        blocking+=("$dir")
    fi

    # Release and checkout builds use separate directories: makepkg reuses a
    # source archive that is already there, and the checkout archive has the
    # same name as the release one but cannot match its checksum.
    local work version s
    version=$(source_version)
    work=${BUILD_DIR:-$SRC/build/arch}/$ARCH_SOURCE
    run mkdir -p "$work"
    # --cleanbuild starts from a clean src/ so an earlier build cannot leak in.
    local -a makepkg_args=(--syncdeps --force --cleanbuild)
    ((ASSUME_YES)) && makepkg_args+=(--noconfirm)
    if [[ $ARCH_SOURCE == checkout ]]; then
        have git || die "git is needed for --from-checkout"
        info "Packaging this checkout ($version) as $PKGNAME"
        run git -C "$SRC" archive --prefix="kopypast-$version/" -o "$work/$PKGNAME-$version.tar.gz" HEAD
        if ((DRY_RUN)); then
            printf '  %s$ (write %s with pkgver=%s)%s\n' "$bold" "$work/PKGBUILD" "$version" "$reset"
        else
            sed "s/^pkgver=.*/pkgver=$version/" "$SRC/packaging/arch/PKGBUILD" >"$work/PKGBUILD"
        fi
        makepkg_args+=(--skipinteg)
        [[ -z $(git -C "$SRC" status --porcelain) ]] || warn "uncommitted changes are not included: --from-checkout packages the last commit."
    else
        info "Building the Arch package of the release pinned in packaging/arch/PKGBUILD"
        run cp "$SRC/packaging/arch/PKGBUILD" "$work/PKGBUILD"
    fi
    if ((DRY_RUN)); then
        printf '  %s$ cd %s && %s%s\n' "$bold" "$(quote "$work")" "$(quote makepkg "${makepkg_args[@]}")" "$reset"
        move_aside "${blocking[@]}"
        printf '  %s$ sudo pacman -U <built package>%s\n' "$bold" "$reset"
        discard_aside
        for s in "${removals[@]}"; do "$s"; done
        return
    fi
    (cd "$work" && run makepkg "${makepkg_args[@]}") ||
        die "the package build failed; nothing was removed or installed"

    local -a packages=()
    local f
    while IFS= read -r f; do
        [[ $f == *-debug-* || ! -f $f ]] || packages+=("$f")
    done < <(cd "$work" && makepkg --packagelist)
    ((${#packages[@]})) || die "makepkg reported success but no package file was found in $work"

    # Also restores when the script is interrupted while pacman runs.
    trap restore_aside EXIT
    move_aside "${blocking[@]}"
    info "Installing ${packages[*]##*/}"
    local -a pacman_args=(-U)
    ((ASSUME_YES)) && pacman_args+=(--noconfirm)
    as_root pacman "${pacman_args[@]}" "${packages[@]}" ||
        die "pacman did not install the package; nothing was replaced"
    discard_aside
    trap - EXIT
    for s in "${removals[@]}"; do "$s"; done
}

cmd_install() {
    if ((ARCH)); then
        [[ -z $WIDGET && -z $MODULE ]] || die "--arch installs both parts system-wide; do not combine it with --widget or --module"
        ((!SHORTCUT_GIVEN)) || die "--arch always builds the global shortcut; do not combine it with --shortcut"
        install_arch
        finish_install
        return
    fi
    WIDGET=${WIDGET:-user}
    if [[ -z $MODULE ]]; then
        MODULE=$WIDGET
        [[ $MODULE == none ]] && MODULE=user
    fi
    [[ $WIDGET =~ ^(user|system|none)$ ]] || die "--widget must be user, system or none"
    [[ $MODULE =~ ^(user|system|none)$ ]] || die "--module must be user, system or none"
    [[ $WIDGET == none && $MODULE == none ]] && die "nothing to install"
    # Run per-user steps first so a root check fails before any sudo.
    [[ $WIDGET == user || $MODULE == user ]] && need_user

    if arch_installed && [[ $WIDGET == system || $MODULE == system ]]; then
        die "the Arch package $PKGNAME is installed; update it with --arch, or remove it first with ./install.sh uninstall --arch"
    fi
    if arch_installed; then
        warn "the Arch package is installed. A per-user copy takes precedence over it; mixing versions is not supported."
        confirm "Continue anyway?" || exit 1
    fi

    printf '\n%sPlan:%s widget: %s, native module: %s (Kopypast %s)\n' "$bold" "$reset" "$WIDGET" "$MODULE" "$(source_version)"
    confirm "Proceed?" || exit 1

    case $MODULE in
        user) install_module_user ;;
        system) install_module_system ;;
    esac
    case $WIDGET in
        user) install_widget_user ;;
        system) install_widget_system ;;
    esac

    # Point out leftovers that would shadow what was just installed.
    if [[ $WIDGET == system ]] && user_widget_installed; then
        warn "a per-user widget is also installed and takes precedence. Remove it with ./install.sh uninstall --widget user"
    fi
    if [[ $MODULE == system ]] && user_module_installed && [[ -f $ENV_FILE ]]; then
        warn "a per-user module is also installed and takes precedence. Remove it with ./install.sh uninstall --module user"
    fi
    if [[ $WIDGET != none && $MODULE == none ]] && ! user_module_installed && ! system_module_installed; then
        info "The widget works without the native module; file backups, shared libraries, backup history and the global shortcut need it."
    fi
    finish_install
}

finish_install() {
    ((DRY_RUN)) && return
    echo
    info "Done. Add Kopypast from the Plasma widget browser if it is not on your panel yet."
    if ((RESTART)); then
        restart_plasma
    elif session_needs_import_path; then
        echo "    Log out and in again to load it. Plasma reads $ENV_FILE only at login,"
        echo "    so restarting Plasma Shell alone does not find the new module;"
        echo "    ./install.sh install --restart-plasma also handles that."
    else
        echo "    Log out and in again, or restart Plasma Shell, to load the new version:"
        echo "    systemctl --user restart plasma-plasmashell"
    fi
}

# QML_IMPORT_PATH of the running session's systemd user manager, which
# starts Plasma Shell. Prints nothing when it is unset or unknown.
session_import_path() {
    have systemctl || return 0
    systemctl --user show-environment 2>/dev/null | sed -n 's/^QML_IMPORT_PATH=//p'
}

# True when a per-user module is installed and set up in the env file, but
# the running session was started before that, so it lacks the import path.
# plasma-plasmashell.service runs plasmashell directly; only the session
# startup sources plasma-workspace/env/*.sh.
session_needs_import_path() {
    user_module_installed && [[ -f $ENV_FILE ]] && grep -qF "$ENV_LINE" "$ENV_FILE" || return 1
    [[ -n ${XDG_RUNTIME_DIR:-} ]] && have systemctl || return 1
    [[ :$(session_import_path): != *:"$USER_QML_ROOT":* ]]
}

restart_plasma() {
    if ! have systemctl || ! systemctl --user is-active --quiet plasma-plasmashell 2>/dev/null; then
        warn "Plasma Shell is not running as a systemd user service here; log out and in again instead."
        return 0
    fi
    if session_needs_import_path; then
        # Add only the module path, keeping the session's other paths, rather
        # than sourcing the env file, which may hold anything.
        local current
        current=$(session_import_path)
        # systemctl shell-escapes values with spaces or special characters
        # ($'...'). Such a value cannot be read back safely without
        # evaluating it, so leave the session alone and ask for a new login.
        if [[ $current =~ [[:space:]\$\'\"\\] ]]; then
            warn "this session's QML_IMPORT_PATH has characters that cannot be read back safely, so it is left unchanged. Log out and in again to load the module."
            return 0
        fi
        info "Adding $USER_QML_ROOT to QML_IMPORT_PATH of this session"
        run systemctl --user set-environment "QML_IMPORT_PATH=$USER_QML_ROOT${current:+:$current}"
    fi
    info "Restarting Plasma Shell"
    run systemctl --user restart plasma-plasmashell
}

# --- uninstall ---------------------------------------------------------------

remove_widget_user() {
    info "Removing the per-user widget"
    if have kpackagetool6; then
        run kpackagetool6 -t Plasma/Applet --remove "$ID"
    else
        run rm -rf "$USER_WIDGET_DIR"
    fi
}

remove_widget_system() {
    pacman_owned "$SYSTEM_WIDGET_DIR/metadata.json" && die "$SYSTEM_WIDGET_DIR belongs to the Arch package; use --arch"
    info "Removing the system widget"
    as_root rm -rf "$SYSTEM_WIDGET_DIR"
}

remove_module_user() {
    info "Removing the per-user module"
    run rm -rf "$USER_QML_ROOT/$MODULE_SUBDIR"
    ((DRY_RUN)) || prune_empty_parents "$USER_QML_ROOT" "$USER_QML_ROOT/$MODULE_SUBDIR"
    if env_file_ours; then
        run rm -f "$ENV_FILE"
    elif [[ -e $ENV_FILE ]]; then
        warn "$ENV_FILE has other content, so it is left in place. Remove the Kopypast line from it yourself if you no longer need it."
    fi
}

remove_module_system() {
    local dir
    dir=$(system_module_dir) || die "cannot find the Qt 6 QML directory"
    pacman_owned "$dir/qmldir" && die "$dir belongs to the Arch package; use --arch"
    info "Removing the system module"
    as_root rm -rf "$dir"
    ((DRY_RUN)) || prune_empty_parents "$SYSTEM_QML_ROOT" "$dir" as_root
}

cmd_uninstall() {
    local explicit=0
    [[ -n $WIDGET || -n $MODULE ]] || ((ARCH)) || explicit=1   # 1: remove all found
    if ((explicit)); then
        WIDGET=all MODULE=all
        arch_installed && ARCH=1
    fi
    WIDGET=${WIDGET:-none} MODULE=${MODULE:-none}
    [[ $WIDGET =~ ^(user|system|all|none)$ ]] || die "--widget must be user, system, all or none"
    [[ $MODULE =~ ^(user|system|all|none)$ ]] || die "--module must be user, system, all or none"

    local -a steps=()
    if ((ARCH)); then
        if arch_installed; then steps+=(remove_arch); else warn "the Arch package is not installed"; fi
    fi
    if [[ $WIDGET == user || $WIDGET == all ]] && user_widget_installed; then
        steps+=(remove_widget_user)
    fi
    if [[ $WIDGET == system || $WIDGET == all ]] && system_widget_installed && ! pacman_owned "$SYSTEM_WIDGET_DIR/metadata.json"; then
        steps+=(remove_widget_system)
    fi
    if [[ $MODULE == user || $MODULE == all ]] && { user_module_installed || env_file_ours; }; then
        steps+=(remove_module_user)
    fi
    if [[ $MODULE == system || $MODULE == all ]] && system_module_installed && ! pacman_owned "$(system_module_dir)/qmldir"; then
        steps+=(remove_module_system)
    fi
    if ((!${#steps[@]})); then
        info "Nothing to remove."
        return
    fi
    # Per-user removals belong to the calling user, not root.
    local s
    for s in "${steps[@]}"; do
        [[ $s == remove_widget_user || $s == remove_module_user ]] && need_user
    done

    printf '\n%sThis removes:%s\n' "$bold" "$reset"
    for s in "${steps[@]}"; do
        case $s in
            remove_arch) echo "  - the Arch package $PKGNAME (widget and module)" ;;
            remove_widget_user) echo "  - the per-user widget in $USER_WIDGET_DIR" ;;
            remove_widget_system) echo "  - the system widget in $SYSTEM_WIDGET_DIR" ;;
            remove_module_user)
                if env_file_ours; then
                    echo "  - the per-user module in $USER_QML_ROOT/$MODULE_SUBDIR and $ENV_FILE"
                else
                    echo "  - the per-user module in $USER_QML_ROOT/$MODULE_SUBDIR"
                fi
                ;;
            remove_module_system) echo "  - the system module in $(system_module_dir)" ;;
        esac
    done
    echo "Your snippets, settings, shared libraries and backup history are kept."
    confirm "Proceed?" || exit 1
    for s in "${steps[@]}"; do "$s"; done
    ((DRY_RUN)) && return
    echo
    info "Done. Log out and in again, or restart Plasma Shell, to unload it."
    ((RESTART)) && restart_plasma
    return 0
}

remove_arch() {
    info "Removing the Arch package"
    local -a args=(-R)
    ((ASSUME_YES)) && args+=(--noconfirm)
    as_root pacman "${args[@]}" "$PKGNAME"
}

# --- interactive -------------------------------------------------------------

interactive() {
    local action how
    cmd_status
    action=$(choose "What do you want to do?" 1 \
        "install|Install or update Kopypast" \
        "uninstall|Uninstall Kopypast (snippets and settings are kept)" \
        "build|Build the native module only" \
        "status|Nothing, just show the status above")
    case $action in
        status) return ;;
        build) cmd_build; return ;;
        uninstall)
            how=$(choose "What should be removed?" 1 \
                "all|Every copy found above" \
                "arch|Only the Arch package" \
                "user|Only the per-user widget and module" \
                "system|Only the system widget and module installed by this script")
            case $how in
                all) ;;
                arch) ARCH=1 ;;
                user | system) WIDGET=$how MODULE=$how ;;
            esac
            cmd_uninstall
            return
            ;;
    esac

    local -a ways=("user|For me only, no root: widget and module in my home folder"
        "system|For all users: widget and module system-wide (uses sudo)")
    have makepkg && ways=("arch|Arch Linux package, managed by pacman (recommended on Arch)" "${ways[@]}")
    ways+=("custom|Let me choose each part")
    how=$(choose "How do you want to install it?" 1 "${ways[@]}")
    case $how in
        arch)
            ARCH=1
            ARCH_SOURCE=$(choose "Which version?" 1 \
                "release|The published release pinned in the PKGBUILD" \
                "checkout|This checkout ($(source_version), last commit)")
            ;;
        user | system) WIDGET=$how MODULE=$how ;;
        custom)
            WIDGET=$(choose "Widget:" 1 "user|For me only" "system|For all users (sudo)" "none|Do not install")
            MODULE=$(choose "Native module (file backups, shared libraries, history, global shortcut):" 1 \
                "user|For me only" "system|For all users (sudo)" "none|Do not install")
            ;;
    esac
    # The PKGBUILD always builds the shortcut.
    if [[ $ARCH == 0 && $MODULE != none ]]; then
        SHORTCUT=$(choose "Global shortcut to copy the last snippet again (needs KGlobalAccel):" 1 \
            "AUTO|Build it if KGlobalAccel is found" "ON|Require it" "OFF|Leave it out")
    fi
    cmd_install
}

# --- main --------------------------------------------------------------------

main() {
    local command='' argc=$#
    if (($#)) && [[ $1 != -* ]]; then
        command=$1
        shift
    fi
    while (($#)); do
        case $1 in
            --widget) WIDGET=${2:?--widget needs a value}; shift ;;
            --widget=*) WIDGET=${1#*=} ;;
            --module) MODULE=${2:?--module needs a value}; shift ;;
            --module=*) MODULE=${1#*=} ;;
            --arch) ARCH=1 ;;
            --from-checkout) ARCH_SOURCE=checkout ;;
            --shortcut) SHORTCUT=${2:?--shortcut needs a value} SHORTCUT_GIVEN=1; shift ;;
            --shortcut=*) SHORTCUT=${1#*=} SHORTCUT_GIVEN=1 ;;
            --tests) RUN_TESTS=1 ;;
            --build-dir) BUILD_DIR=$(realpath -m "${2:?--build-dir needs a value}"); shift ;;
            --build-dir=*) BUILD_DIR=$(realpath -m "${1#*=}") ;;
            --restart-plasma) RESTART=1 ;;
            -y | --yes) ASSUME_YES=1 ;;
            -n | --dry-run) DRY_RUN=1 ;;
            -h | --help) usage; exit 0 ;;
            *) die "unknown option $1 (see ./install.sh --help)" ;;
        esac
        shift
    done
    SHORTCUT=${SHORTCUT^^}
    [[ $SHORTCUT =~ ^(AUTO|ON|OFF)$ ]] || die "--shortcut must be auto, on or off"
    [[ $ARCH_SOURCE == checkout && $ARCH == 0 ]] && die "--from-checkout needs --arch"

    if [[ -z $command ]]; then
        if ((argc)); then
            command=install
        elif [[ -t 0 && -t 1 ]]; then
            interactive
            return
        else
            usage
            exit 1
        fi
    fi
    case $command in
        install) cmd_install ;;
        uninstall | remove) cmd_uninstall ;;
        build) cmd_build ;;
        status) cmd_status ;;
        help) usage ;;
        *) die "unknown command $command (see ./install.sh --help)" ;;
    esac
}

main "$@"
