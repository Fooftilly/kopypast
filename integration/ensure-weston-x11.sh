#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# For CI in an Arch container, after Weston is installed. The Wayland tests
# run Weston inside Xvfb, so that xdotool can send real input, and need its
# X11 backend. Arch's 16.0.93 package does not include that backend; replace
# it with the last package known to work. Does nothing once Arch ships the
# backend again.
set -euo pipefail

has_x11_backend() {
    compgen -G '/usr/lib/libweston-*/x11-backend.so' >/dev/null
}

if ! has_x11_backend; then
    echo "$(pacman -Q weston) has no X11 backend; installing 15.0.1-3"
    # The installed package already pulled in the libraries. Skip the version
    # check: only the unused DRM backend needs an older libdisplay-info.
    pacman -Udd --noconfirm \
        https://archive.archlinux.org/packages/w/weston/weston-15.0.1-3-x86_64.pkg.tar.zst
    has_x11_backend
fi
pacman -Q weston
