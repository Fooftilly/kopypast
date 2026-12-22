#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# For CI in an Arch container, after Weston is installed. The Wayland tests
# run Weston inside Xvfb, so that xdotool can send real input, and need its
# X11 backend. Arch's 16.0.93 package does not include that backend; replace
# it with the last package known to work. Does nothing once Arch ships the
# backend again.
set -euo pipefail

archive=https://archive.archlinux.org/packages

has_x11_backend() {
    compgen -G '/usr/lib/libweston-*/x11-backend.so' >/dev/null
}

# The archive sometimes does not answer. pacman gives up on a file after ten
# seconds, so try again a few times, waiting longer each time.
retry() {
    local attempt
    for attempt in 1 2 3 4; do
        "$@" && return 0
        echo "Attempt $attempt failed: $*"
        sleep $((attempt * 15))
    done
    "$@"
}

if ! has_x11_backend; then
    echo "$(pacman -Q weston) has no X11 backend; installing 15.0.1-3"
    # Weston 15 needs libdisplay-info.so.3, while the rest of the system uses
    # a newer version. Download and verify the old package, then add only its
    # versioned library next to the current one.
    cache=$(mktemp -d)
    trap 'rm -rf "$cache"' EXIT
    chmod 755 "$cache"
    retry pacman -Uddw --noconfirm --cachedir "$cache" \
        "$archive/l/libdisplay-info/libdisplay-info-0.3.0-1-x86_64.pkg.tar.zst"
    bsdtar -xf "$cache"/libdisplay-info-0.3.0-1-x86_64.pkg.tar.zst -C / \
        --include 'usr/lib/libdisplay-info.so.3' --include 'usr/lib/libdisplay-info.so.0.3.0'
    ldconfig
    # The installed Weston already pulled in the other libraries.
    retry pacman -Udd --noconfirm "$archive/w/weston/weston-15.0.1-3-x86_64.pkg.tar.zst"
    has_x11_backend
fi

# Report a missing library here rather than as a test failure.
if ldd /usr/bin/weston /usr/lib/libweston-*/x11-backend.so | grep 'not found'; then
    exit 1
fi
weston --version
