#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Run the installed widget in a real Plasma panel: plasmashell under KWin,
# with real pointer input (xdotool on X11, KWin's fake input on Wayland). Covers opening the popup from the
# panel, dragging a snippet into a separate client, a refused drop, and
# closing on focus loss with and without pinning.
#
# QT_QPA_PLATFORM=xcb: kwin_x11 and plasmashell on the X server in DISPLAY.
# QT_QPA_PLATFORM=wayland: kwin_wayland on a virtual output, with input
# from integration/fake-input; every client uses Wayland.
# Run inside dbus-run-session, for X11 also inside
# xvfb-run -s "-screen 0 1600x900x24".
set -euo pipefail
root=$(pwd)
sandbox=$(mktemp -d)
pids=()
qml=${KOPYPAST_QML_TOOL:-/usr/lib/qt6/bin/qml}
width=1600
height=900
cleanup() {
    local status=$?
    for ((i = ${#pids[@]} - 1; i >= 0; i--)); do
        kill "${pids[i]}" 2>/dev/null || true
        wait "${pids[i]}" 2>/dev/null || true
    done
    if ((status != 0)); then
        for log in "$sandbox"/*.log; do
            [[ -f "$log" ]] && { echo "== $(basename "$log")"; tail -n 300 "$log"; }
        done
    fi
    rm -rf "$sandbox"
}
trap cleanup EXIT

export HOME="$sandbox/home"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_RUNTIME_DIR="$sandbox/runtime"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
export LANG=C.UTF-8
export QT_FORCE_STDERR_LOGGING=1
export QT_LOGGING_RULES="*.warning=true;*.critical=true;qml.debug=true"
# The probes below read their commands from a local file.
export QML_XHR_ALLOW_FILE_READ=1
output_display="${DISPLAY:-}"
control="$sandbox/control.json"
echo '{}' >"$control"

wait_marker() {
    local pid=$1 log=$2 marker=$3 tries=${4:-60}
    for ((attempt = 0; attempt < tries; attempt++)); do
        grep -Fq -- "$marker" "$log" && return 0
        if ! kill -0 "$pid" 2>/dev/null; then
            grep -Fq -- "$marker" "$log" && return 0
            echo "Process exited before marker: $marker"
            return 1
        fi
        sleep 0.5
    done
    echo "Missing marker: $marker"
    return 1
}

count_marker() {
    grep -Fc -- "$2" "$1" || true
}

has_name() {
    dbus-send --session --print-reply --dest=org.freedesktop.DBus / \
        org.freedesktop.DBus.NameHasOwner "string:$1" 2>/dev/null | grep -q 'boolean true'
}

wait_name() {
    for attempt in {1..60}; do
        has_name "$1" && return 0
        sleep 0.5
    done
    echo "$1 did not appear on the session bus"
    return 1
}

case "$QT_QPA_PLATFORM" in
    xcb)
        export XDG_SESSION_TYPE=x11
        KWIN_COMPOSE=N kwin_x11 --replace >"$sandbox/kwin.log" 2>&1 &
        pids+=($!)
        wait_name org.kde.KWin
        ;;
    wayland)
        export XDG_SESSION_TYPE=wayland
        # KWin's nested backends need DRI3 or GPU buffers that a CI container
        # lacks, so KWin runs on its virtual output. Pointer input comes from
        # kopypast-input through KWin's fake input protocol. KWin normally
        # offers it only to clients whose desktop file asks for it; this
        # compositor exists only for the test, so those checks are off.
        mkdir -p "$sandbox/bin"
        protocol=/usr/share/plasma-wayland-protocols/fake-input.xml
        wayland-scanner client-header "$protocol" "$sandbox/bin/fake-input-client-protocol.h"
        wayland-scanner private-code "$protocol" "$sandbox/bin/fake-input-protocol.c"
        cc -O2 -Wall -Werror -I"$sandbox/bin" -o "$sandbox/bin/kopypast-input" \
            "$root/integration/fake-input/kopypast-input.c" "$sandbox/bin/fake-input-protocol.c" -lwayland-client -lm
        export WAYLAND_DISPLAY=kopypast-panel
        KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_COMPOSE=Q kwin_wayland --virtual --width "$width" --height "$height" \
            --socket "$WAYLAND_DISPLAY" --no-lockscreen >"$sandbox/kwin.log" 2>&1 &
        pids+=($!)
        for attempt in {1..60}; do
            [[ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]] && break
            sleep 0.5
        done
        test -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY"
        wait_name org.kde.KWin
        unset DISPLAY
        ;;
    *) exit 2 ;;
esac

# Services that D-Bus starts on demand, such as kactivitymanagerd, need the
# session's display and directories.
dbus-update-activation-environment HOME XDG_DATA_HOME XDG_CONFIG_HOME XDG_CACHE_HOME XDG_RUNTIME_DIR \
    XDG_SESSION_TYPE QT_QPA_PLATFORM QT_QUICK_BACKEND LANG ${DISPLAY:+DISPLAY} ${WAYLAND_DISPLAY:+WAYLAND_DISPLAY}

namespace=$(jq -er '.KPlugin.Id' package/metadata.json)
# {YEAR} is resolved when the drag starts; the receiver expects the result.
snippet='{"title":"Drag","text":"    Kopypast drag and drop {YEAR}\n<b>literal</b>\tčćž 日本語 😀\n"}'
seed=$(jq -cn --argjson s "$snippet" '[range(5) as $i | $s + {id: ("s" + ($i|tostring))}]')

kpackagetool6 -t Plasma/Applet --install "$root/package" >/dev/null
ui="$XDG_DATA_HOME/plasma/plasmoids/$namespace/contents/ui"
# The native module is not built here. A stand-in for its GlobalShortcut
# reports when the widget tells it that it was removed.
perl -0pi -e '
    s/"import io\.github\.fooftilly\.kopypast\.fileio 1\.0; GlobalShortcut \{\}"/"import QtQuick; QtObject { property string componentName; property string componentDisplayName; property string actionName; property string text; property string shortcut; property string status; property bool removed: false; signal activated(); onRemovedChanged: console.warn(\\"KOPYPAST_SHORTCUT_REMOVED \\" + removed) }"/;
' "$ui/main.qml"
grep -Fq KOPYPAST_SHORTCUT_REMOVED "$ui/main.qml"
# Test-only probes in the disposable installed copy. They seed snippets,
# apply settings written to the control file, and report the panel icon,
# the popup state, the first snippet's position and the drag's outcome.
# Opening, dragging and focus changes all follow real input.
SEED="$seed" CONTROL="$control" perl -0pi -e '
    s/^    id: root\n/    id: root\n    Component.onCompleted: {\n        const seed = JSON.stringify($ENV{SEED});\n        if (typeof libraryRouter !== "undefined") libraryRouter.localConfig = seed; else snippetModel.loadFromConfig(seed);\n    }\n    onExpandedChanged: console.warn("KOPYPAST_EXPANDED " + expanded)\n    Timer { running: true; repeat: true; interval: 300; property string last: "{}"; onTriggered: { const request = new XMLHttpRequest(); request.onreadystatechange = function() { if (request.readyState !== XMLHttpRequest.DONE) return; const text = request.responseText.trim(); if (!text || text === last) return; last = text; const settings = JSON.parse(text); for (const key in settings) plasmoid.configuration[key] = settings[key]; console.warn("KOPYPAST_CONTROL " + text) }; request.open("GET", "file:\/\/$ENV{CONTROL}"); request.send() } }\n/m;
    s/^    compactRepresentation: Item \{\n/    compactRepresentation: Item {\n        id: probeCompact\n        Timer { running: true; repeat: true; interval: 1000; onTriggered: { const p = probeCompact.mapToGlobal(probeCompact.width \/ 2, probeCompact.height \/ 2); console.warn("KOPYPAST_PANEL_ICON " + Math.round(p.x) + " " + Math.round(p.y) + " " + Math.round(probeCompact.width) + " " + Math.round(probeCompact.height)) } }\n/m;
    s/^(        Component\.onCompleted: Qt\.callLater\(focusOnOpen\)\n)/$1        Timer { running: true; repeat: true; interval: 500; onTriggered: { const d = snippetList.itemAtIndex(0); if (root.expanded && d) { const s = d.mapToGlobal(d.width \/ 2, d.height \/ 2); const w = d.Window.window; console.warn("KOPYPAST_ROW " + Math.round(s.x) + " " + Math.round(s.y) + " " + w.x + " " + w.y + " " + w.width + " " + w.height); console.warn("KOPYPAST_POPUP_ACTIVE " + w.active); console.warn("KOPYPAST_AWAY inside=" + closeController.pointerInside + " active=" + closeController.windowActive + " holding=" + closeController.holding + " enabled=" + closeController.closeWhenAway) } const first = snippetList.records[0]; if (!first) return; const live = snippetModel.snippets[snippetModel.indexOfId(first.id)]; const stored = JSON.parse(plasmoid.configuration.snippets).find(function(x) { return x.id === first.id }); console.warn("KOPYPAST_USAGE " + first.id + " " + live.usageCount + " " + (stored ? (stored.usageCount === undefined ? 0 : stored.usageCount) : -1)) } }\n/m;
    s/^                    onDropped: function\(snippetId\) \{ snippetActions\.finishDrop\(snippetId\) \}\n/                    onDropped: function(snippetId) { const recorded = snippetActions.finishDrop(snippetId); console.warn("KOPYPAST_DROP_USED " + snippetId + " " + recorded) }\n/m;
' "$ui/main.qml"
perl -0pi -e '
    s/^(        started\(snippetId\)\n)/$1        console.warn("KOPYPAST_DRAG_STARTED")\n/m;
    s/^(    function finish\(dropAction\) \{\n)/$1        console.warn("KOPYPAST_DRAG_FINISHED " + dropAction)\n/m;
' "$ui/SnippetDragSource.qml"
for probe in KOPYPAST_EXPANDED KOPYPAST_CONTROL KOPYPAST_PANEL_ICON KOPYPAST_ROW KOPYPAST_POPUP_ACTIVE KOPYPAST_DROP_USED; do
    grep -Fq "$probe" "$ui/main.qml" || { echo "Probe $probe not inserted"; exit 1; }
done
# A longer away delay leaves time for the test's own steps: the pointer
# returning in time must not depend on how fast the receiver reported focus.
perl -0pi -e 's/^    property int awayDelay: 1500\n/    property int awayDelay: 3000\n/m' "$ui/PopupCloseController.qml"
grep -Fq "property int awayDelay: 3000" "$ui/PopupCloseController.qml"
grep -Fq KOPYPAST_DRAG_STARTED "$ui/SnippetDragSource.qml"
grep -Fq KOPYPAST_DRAG_FINISHED "$ui/SnippetDragSource.qml"

shell_log="$sandbox/plasmashell.log"
plasmashell --no-respawn >"$shell_log" 2>&1 &
shell=$!
pids+=("$shell")
wait_name org.kde.plasmashell
# Replace the default layout with one panel on the left holding the widget.
layout="panels().forEach(function(panel) { panel.remove() });
var panel = new Panel;
panel.location = 'left';
panel.height = 48;
panel.addWidget('$namespace');"
for attempt in {1..20}; do
    dbus-send --session --print-reply --dest=org.kde.plasmashell /PlasmaShell \
        org.kde.PlasmaShell.evaluateScript "string:$layout" >"$sandbox/layout.out" 2>&1 && break
    sleep 1
done
wait_marker "$shell" "$shell_log" KOPYPAST_PANEL_ICON
sleep 2
read -r _ icon_x icon_y icon_w icon_h < <(grep -o 'KOPYPAST_PANEL_ICON -\?[0-9]* -\?[0-9]* [0-9]* [0-9]*' "$shell_log" | tail -n 1)
echo "Panel icon at $icon_x $icon_y (${icon_w}x$icon_h)"
((icon_w > 0 && icon_h > 0 && icon_x >= 0 && icon_x < 200 && icon_y >= 0 && icon_y < height)) || {
    echo "The widget is not in a left panel"
    exit 1
}

# Real pointer input, in xdotool's syntax, in screen coordinates.
pointer() {
    if [[ "$QT_QPA_PLATFORM" == wayland ]]; then
        "$sandbox/bin/kopypast-input" "$@"
    else
        DISPLAY="$output_display" xdotool "$@"
    fi
}

click() {
    pointer mousemove "$1" "$2" sleep 0.3 click 1
}

# The latest reported popup state: true or false.
expanded() {
    grep -o 'KOPYPAST_EXPANDED [a-z]*' "$shell_log" | tail -n 1 | cut -d' ' -f2
}

wait_expanded() {
    for attempt in {1..20}; do
        [[ "$(expanded)" == "$1" ]] && return 0
        sleep 0.25
    done
    echo "Popup expanded is '$(expanded)', expected $1"
    return 1
}

# Stays as it is for a while.
hold_expanded() {
    for attempt in {1..8}; do
        [[ "$(expanded)" == "$1" ]] || { echo "Popup expanded changed to '$(expanded)', expected $1"; return 1; }
        sleep 0.25
    done
}

settings() {
    local before
    before=$(count_marker "$shell_log" KOPYPAST_CONTROL)
    echo "$1" >"$control"
    for attempt in {1..20}; do
        (($(count_marker "$shell_log" KOPYPAST_CONTROL) > before)) && return 0
        sleep 0.25
    done
    echo "Settings were not applied: $1"
    return 1
}

open_popup() {
    if [[ "$(expanded)" != true ]]; then
        click "$icon_x" "$icon_y"
        wait_expanded true
    fi
    local rows
    rows=$(count_marker "$shell_log" KOPYPAST_ROW)
    for attempt in {1..20}; do
        (($(count_marker "$shell_log" KOPYPAST_ROW) > rows)) && break
        sleep 0.25
    done
    read -r _ row_x row_y popup_x popup_y popup_w popup_h < <(grep -o 'KOPYPAST_ROW .*' "$shell_log" | tail -n 1)
    echo "Popup at $popup_x $popup_y (${popup_w}x$popup_h), first snippet at $row_x $row_y"
    ((row_x > icon_x && row_x < width && row_y > 0 && row_y < height)) || {
        echo "The first snippet is not on screen beside the panel"
        return 1
    }
}

usage() {
    grep -o 'KOPYPAST_USAGE [^ ]* -\?[0-9]* -\?[0-9]*' "$shell_log" | tail -n 1 | cut -d' ' -f2-
}

wait_usage() {
    for attempt in {1..20}; do
        [[ "$(usage)" == "$1 $2 $2" ]] && return 0
        sleep 0.5
    done
    echo "Use count is $(usage), expected $1 $2 $2"
    return 1
}

# A maximized receiver fills the screen right of the panel; the popup stays
# above it, so drop and click well right of the popup.
receiver=""
start_receiver() {
    local mode=$1 log="$sandbox/receiver-$1.log"
    "$qml" "$root/integration/drag-peer/Receiver.qml" -- "$mode" maximized >"$log" 2>&1 &
    receiver=$!
    pids+=("$receiver")
    wait_marker "$receiver" "$log" KOPYPAST_RECEIVER_READY
    sleep 1
}

stop_receiver() {
    kill "$receiver" 2>/dev/null || true
    wait "$receiver" 2>/dev/null || true
}

target_x=$((width - 200))
target_y=$((height / 2))

# Whether the popup window is active, as last reported.
popup_active() {
    grep -o 'KOPYPAST_POPUP_ACTIVE [a-z]*' "$shell_log" | tail -n 1 | cut -d' ' -f2
}

# Clicks the receiver and requires focus to move there: the popup must be
# the active window first (reported after this open), the receiver must not
# be, and the click must make the receiver active again.
click_outside() {
    local log="$sandbox/receiver-$1.log" before activations
    before=$(count_marker "$shell_log" KOPYPAST_POPUP_ACTIVE)
    for attempt in {1..40}; do
        (($(count_marker "$shell_log" KOPYPAST_POPUP_ACTIVE) > before)) && [[ "$(popup_active)" == true ]] && break
        sleep 0.25
    done
    [[ "$(popup_active)" == true ]] || { echo "The open popup is not the active window"; return 1; }
    if [[ "$(grep -o 'KOPYPAST_RECEIVER_ACTIVE [a-z]*' "$log" | tail -n 1)" == "KOPYPAST_RECEIVER_ACTIVE true" ]]; then
        echo "The receiver is still active while the popup is open"
        return 1
    fi
    activations=$(count_marker "$log" "KOPYPAST_RECEIVER_ACTIVE true")
    pointer mousemove "$target_x" 150 sleep 0.3 click 1
    for attempt in {1..20}; do
        (($(count_marker "$log" "KOPYPAST_RECEIVER_ACTIVE true") > activations)) && return 0
        sleep 0.25
    done
    echo "The click did not activate the receiver"
    return 1
}

drag_to_receiver() {
    local log=$1 finished
    finished=$(count_marker "$shell_log" KOPYPAST_DRAG_FINISHED)
    pointer mousemove "$row_x" "$row_y" sleep 0.3 mousedown 1 sleep 0.2 \
        mousemove $((row_x + 15)) "$row_y" sleep 0.2 mousemove $((row_x + 40)) $((row_y + 5)) sleep 0.2 \
        mousemove $(((row_x + target_x) / 2)) $(((row_y + target_y) / 2)) sleep 0.2 \
        mousemove "$target_x" "$target_y" sleep 0.3 mousemove $((target_x + 5)) $((target_y + 5)) sleep 0.5 mouseup 1
    for attempt in {1..20}; do
        (($(count_marker "$shell_log" KOPYPAST_DRAG_FINISHED) > finished)) && break
        sleep 0.5
    done
    (($(count_marker "$shell_log" KOPYPAST_DRAG_FINISHED) > finished)) || { echo "The drag did not finish"; return 1; }
    grep -Fq KOPYPAST_DROP_ENTERED "$log" || { echo "The drag never reached the receiver"; return 1; }
}

last_drag_result() {
    grep -o 'KOPYPAST_DRAG_FINISHED [0-9]*' "$shell_log" | tail -n 1 | cut -d' ' -f2
}

# 1. Clicking the panel icon opens the popup and clicking it again closes it.
# The popup's content, which reports the use counts, exists from then on.
start_receiver accept
open_popup
wait_marker "$shell" "$shell_log" KOPYPAST_USAGE
read -r first_id first_count first_stored < <(usage)
[[ "$first_count" == "$first_stored" ]] || { echo "Saved use count differs: $(usage)"; exit 1; }
click "$icon_x" "$icon_y"
wait_expanded false
echo "PASS panel icon toggles the popup"

# 2. An accepted drop delivers the resolved text, counts one use and closes
# the unpinned popup.
open_popup
drag_to_receiver "$sandbox/receiver-accept.log"
wait_marker "$receiver" "$sandbox/receiver-accept.log" KOPYPAST_DROP_TEXT_OK
wait_marker "$shell" "$shell_log" KOPYPAST_DROP_USED
[[ "$(last_drag_result)" == 1 ]] || { echo "Accepted drop reported $(last_drag_result)"; exit 1; }
test "$(count_marker "$shell_log" KOPYPAST_DROP_USED)" -eq 1
grep -Fq "KOPYPAST_DROP_USED $first_id true" "$shell_log"
wait_usage "$first_id" $((first_count + 1))
wait_expanded false
echo "PASS accepted drop from the panel popup"
stop_receiver

# 3. A refused drop transfers nothing, is not a use and schedules no close.
# Focus-loss closing is off here so only the drop decides. The pointer goes
# back into the popup at once, before closing on staying away can start.
settings '{"closeOnFocusLoss":false,"isPinned":false}'
start_receiver refuse
open_popup
drag_to_receiver "$sandbox/receiver-refuse.log"
pointer mousemove "$row_x" "$row_y"
grep -Fq KOPYPAST_DROP_REFUSED "$sandbox/receiver-refuse.log"
if grep -Fq KOPYPAST_DROP_RECEIVED "$sandbox/receiver-refuse.log"; then
    echo "A refused drag delivered its text"
    exit 1
fi
[[ "$(last_drag_result)" == 0 ]] || { echo "Refused drop reported $(last_drag_result)"; exit 1; }
test "$(count_marker "$shell_log" KOPYPAST_DROP_USED)" -eq 1
hold_expanded true
wait_usage "$first_id" $((first_count + 1))
echo "PASS refused drop from the panel popup"
click "$icon_x" "$icon_y"
wait_expanded false
stop_receiver

# 4. Focus loss: clicking another window closes the popup at once when the
# setting is on, and once the pointer has stayed away when it is off. A
# pinned popup stays open.
start_receiver accept
settings '{"closeOnFocusLoss":true,"isPinned":false}'
open_popup
click_outside accept
wait_expanded false
echo "PASS focus loss closes the popup"

settings '{"closeOnFocusLoss":false,"isPinned":false}'
open_popup
click_outside accept
pointer mousemove "$row_x" "$row_y"
hold_expanded true
echo "PASS focus loss keeps the popup with closing off while the pointer returns"
# The receiver keeps focus while the pointer visits the popup, so leaving
# again needs no new focus change.
[[ "$(popup_active)" == false ]] || { echo "The popup became active again"; exit 1; }
[[ "$(grep -o 'KOPYPAST_RECEIVER_ACTIVE [a-z]*' "$sandbox/receiver-accept.log" | tail -n 1)" == "KOPYPAST_RECEIVER_ACTIVE true" ]] \
    || { echo "The receiver lost focus while the pointer was in the popup"; exit 1; }
# Leave the way a real mouse does: a few motions inside the popup, then
# across its edge. A single jump straight into the receiver sometimes left
# the popup's HoverHandler hovered on Wayland, as if no pointer leave came.
edge_x=$((popup_x + popup_w))
pointer mousemove $((edge_x - 40)) "$row_y" sleep 0.1 mousemove $((edge_x - 8)) "$row_y" sleep 0.1 \
    mousemove $((edge_x + 8)) "$row_y" sleep 0.1 mousemove $((edge_x + 40)) "$row_y" sleep 0.1 \
    mousemove "$target_x" 150
for attempt in {1..40}; do
    [[ "$(expanded)" == false ]] && break
    sleep 0.25
done
[[ "$(expanded)" == false ]] || { echo "The popup did not close"; grep -o 'KOPYPAST_AWAY .*' "$shell_log" | tail -n 3; exit 1; }
echo "PASS closing off closes the popup once the pointer stays away"

settings '{"closeOnFocusLoss":true,"isPinned":true}'
open_popup
click_outside accept
hold_expanded true
echo "PASS focus loss keeps a pinned popup"
settings '{"closeOnFocusLoss":true,"isPinned":false}'
sleep 1
[[ "$(expanded)" == true ]] && click "$icon_x" "$icon_y"
wait_expanded false
stop_receiver

# 5. Removing the widget tells the global shortcut to release its key.
test "$(count_marker "$shell_log" KOPYPAST_SHORTCUT_REMOVED)" -eq 0
dbus-send --session --print-reply --dest=org.kde.plasmashell /PlasmaShell \
    org.kde.PlasmaShell.evaluateScript \
    "string:panels().forEach(function(panel) { panel.widgets('$namespace').forEach(function(widget) { widget.remove() }) });" >/dev/null
wait_marker "$shell" "$shell_log" "KOPYPAST_SHORTCUT_REMOVED true"
echo "PASS removing the widget releases its global shortcut"

kill -0 "$shell"
echo "Panel session verified with $QT_QPA_PLATFORM"
